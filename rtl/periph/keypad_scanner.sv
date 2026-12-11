// ============================================================================
// keypad_scanner.sv - 4x4 matrix keypad scanner with debounce
// PG-16 calculator peripheral (SPEC.md §7, §9)
// ----------------------------------------------------------------------------
// Operation
//   * Rows are driven active-low one at a time (others high). Each row is held
//     for one "row slot" of CLK_HZ/SCAN_HZ clocks (1 ms at the default
//     SCAN_HZ = 1000, i.e. a ~1 kHz row scan; full matrix every 4 ms).
//   * cols_n (pulled up, active-low) pass through a 2-FF synchronizer and are
//     sampled in the LAST clock of each row slot, so the row line and the
//     synchronizer have had a full slot to settle.
//   * After row 3 has been sampled a 16-bit snapshot of the whole matrix
//     (bit index = row*4 + col, 1 = pressed) is complete. A snapshot must be
//     identical for DEB_SCANS consecutive full scans (= DEBOUNCE_MS, 20 ms by
//     default) before it is accepted as the new debounced state.
//   * Event rule (one event per press, no auto-repeat, rollover ignored):
//       key_valid pulses for exactly one clock when the debounced state goes
//       from "no key pressed" to "exactly one key pressed". Holding the key
//       produces nothing more. If two or more keys are pressed together no
//       event is generated, and a new event requires all keys to be released
//       first (so pressing a second key while holding one is ignored, and
//       matrix ghosting with 3 keys can never produce a wrong code).
//   * key_code is held stable from the key_valid pulse until the next event.
//
// Simulation: SIM_DIV divides the row slot length (and therefore the whole
// scan / debounce timing) - e.g. SIM_DIV = 1000 makes "1 ms" = 27 clocks at
// 27 MHz. Keep SIM_DIV = 1 for hardware.
//
// Key code map (SPEC §7):    col0 col1 col2 col3
//                     row0:   7    8    9    D(÷)
//                     row1:   4    5    6    C(×)
//                     row2:   1    2    3    B(−)
//                     row3:   F(C) 0    E(=) A(+)
// ============================================================================
`timescale 1ns / 1ps

module keypad_scanner #(
    parameter int CLK_HZ      = 27_000_000,
    parameter int SCAN_HZ     = 1000,   // row switch rate
    parameter int DEBOUNCE_MS = 20,
    parameter int SIM_DIV     = 1       // >1 only in simulation
) (
    input  logic       clk,
    input  logic       rst,       // synchronous, active high
    output logic [3:0] rows_n,    // to keypad rows, active-low
    input  logic [3:0] cols_n,    // from keypad columns, active-low, pulled up
    output logic       key_valid, // 1-cycle pulse per debounced press
    output logic [3:0] key_code
);
    // ---------------- derived timing ----------------
    localparam int SLOT_RAW  = CLK_HZ / SCAN_HZ / SIM_DIV;
    localparam int SLOT      = (SLOT_RAW < 4) ? 4 : SLOT_RAW;        // clocks per row
    localparam int SW        = $clog2(SLOT);
    // full scan = 4 row slots; number of equal scans needed for DEBOUNCE_MS
    localparam int DEB_RAW   = (DEBOUNCE_MS * SCAN_HZ) / (1000 * 4);
    localparam int DEB_SCANS = (DEB_RAW < 2) ? 2 : DEB_RAW;          // 5 by default
    localparam int DW        = $clog2(DEB_SCANS + 1);

    // ---------------- column synchronizer ----------------
    logic [3:0] cols_meta, cols_sync;
    always_ff @(posedge clk) begin
        if (rst) begin
            cols_meta <= 4'hF;
            cols_sync <= 4'hF;
        end else begin
            cols_meta <= cols_n;
            cols_sync <= cols_meta;
        end
    end

    // ---------------- row scan ----------------
    logic [SW-1:0] slot_cnt;
    logic [1:0]    row;
    logic          sample;              // last clock of a row slot
    assign sample = (slot_cnt == SW'(SLOT - 1));

    always_ff @(posedge clk) begin
        if (rst) begin
            slot_cnt <= '0;
            row      <= 2'd0;
        end else if (sample) begin
            slot_cnt <= '0;
            row      <= row + 2'd1;
        end else begin
            slot_cnt <= slot_cnt + 1'b1;
        end
    end

    always_comb begin
        case (row)
            2'd0:    rows_n = 4'b1110;
            2'd1:    rows_n = 4'b1101;
            2'd2:    rows_n = 4'b1011;
            default: rows_n = 4'b0111;
        endcase
    end

    // ---------------- snapshot + debounce ----------------
    logic [15:0]   scan_acc;    // pressed bits collected during current scan
    logic [15:0]   snap;        // complete snapshot (valid when scan_done)
    logic          scan_done;
    logic [15:0]   last_snap;   // previous complete snapshot
    logic [DW-1:0] stable_cnt;  // consecutive identical snapshots
    logic [15:0]   deb_state;   // debounced matrix state

    // merge the row being sampled now into the accumulated scan
    assign snap = (row == 2'd0) ? {scan_acc[15:4], ~cols_sync} :
                  (row == 2'd1) ? {scan_acc[15:8], ~cols_sync, scan_acc[3:0]} :
                  (row == 2'd2) ? {scan_acc[15:12], ~cols_sync, scan_acc[7:0]} :
                                  {~cols_sync, scan_acc[11:0]};
    assign scan_done = sample && (row == 2'd3);

    // exactly-one-key detection and encoding of the snapshot
    logic       one_hot;
    logic [3:0] idx;
    logic [4:0] n_keys;
    always_comb begin
        n_keys = 5'd0;
        idx    = 4'd0;
        for (int i = 0; i < 16; i++) begin
            n_keys = n_keys + {4'd0, snap[i]};
            idx    = idx | (snap[i] ? 4'(i) : 4'd0);   // exact when one-hot
        end
    end
    assign one_hot = (n_keys == 5'd1);

    // matrix position (row*4+col) -> key code, SPEC §7
    function automatic logic [3:0] pos2code(input logic [3:0] p);
        case (p)
            4'd0:  pos2code = 4'h7;  4'd1:  pos2code = 4'h8;
            4'd2:  pos2code = 4'h9;  4'd3:  pos2code = 4'hD;  // ÷
            4'd4:  pos2code = 4'h4;  4'd5:  pos2code = 4'h5;
            4'd6:  pos2code = 4'h6;  4'd7:  pos2code = 4'hC;  // ×
            4'd8:  pos2code = 4'h1;  4'd9:  pos2code = 4'h2;
            4'd10: pos2code = 4'h3;  4'd11: pos2code = 4'hB;  // −
            4'd12: pos2code = 4'hF;  4'd13: pos2code = 4'h0;  // C, 0
            4'd14: pos2code = 4'hE;  4'd15: pos2code = 4'hA;  // =, +
            default: pos2code = 4'h0;
        endcase
    endfunction

    always_ff @(posedge clk) begin
        if (rst) begin
            scan_acc   <= '0;
            last_snap  <= '0;
            stable_cnt <= '0;
            deb_state  <= '0;
            key_valid  <= 1'b0;
            key_code   <= 4'h0;
        end else begin
            key_valid <= 1'b0;
            if (sample) scan_acc <= snap;
            if (scan_done) begin
                if (snap != last_snap) begin
                    last_snap  <= snap;       // contacts changed: restart timer
                    stable_cnt <= '0;
                end else if (stable_cnt != DW'(DEB_SCANS)) begin
                    stable_cnt <= stable_cnt + 1'b1;
                    // accept after DEB_SCANS identical scans (~DEBOUNCE_MS)
                    if (stable_cnt == DW'(DEB_SCANS - 1)) begin
                        deb_state <= snap;
                        if (deb_state == 16'h0 && one_hot) begin
                            key_valid <= 1'b1;
                            key_code  <= pos2code(idx);
                        end
                    end
                end
            end
        end
    end

endmodule

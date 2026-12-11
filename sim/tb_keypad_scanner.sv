// tb_keypad_scanner.sv - self-checking testbench for rtl/periph/keypad_scanner.sv
//
// Behavioural 4x4 keypad: each key is a contact between a row and a column.
// A column reads 0 when any closed contact connects it to a row that is
// currently driven low (pull-ups otherwise). Presses and releases bounce
// (random contact chatter for ~3 ms) before settling.
//
// Timing is scaled with SIM_DIV = 1000, so 1 "ms" = 27 clocks (1 us of
// simulated time). All durations below are in these scaled ms.
`timescale 1ns / 1ps

module tb_keypad_scanner;
    localparam int CLK_HZ  = 27_000_000;
    localparam int SIM_DIV = 1000;
    localparam int MS      = CLK_HZ / 1000 / SIM_DIV;   // clocks per scaled ms
    localparam real TCLK   = 1.0e9 / CLK_HZ;

    logic clk = 0, rst = 1;
    logic [3:0] rows_n, cols_n;
    logic key_valid;
    logic [3:0] key_code;

    always #(TCLK / 2) clk = ~clk;

    keypad_scanner #(.CLK_HZ(CLK_HZ), .SIM_DIV(SIM_DIV)) dut (.*);

    // ---------------- keypad model ----------------
    logic [15:0] contact = '0;          // bit r*4+c = switch closed
    always_comb begin
        for (int c = 0; c < 4; c++) begin
            cols_n[c] = 1'b1;
            for (int r = 0; r < 4; r++)
                if (contact[r * 4 + c] && !rows_n[r]) cols_n[c] = 1'b0;
        end
    end

    // expected code for matrix position r*4+c (SPEC §7 layout)
    //   7 8 9 ÷ / 4 5 6 × / 1 2 3 − / C 0 = +
    function automatic logic [3:0] exp_code(input int pos);
        logic [63:0] tbl;
        tbl = 64'hA_E_0_F__B_3_2_1__C_6_5_4__D_9_8_7;   // nibble[pos]
        return tbl[pos * 4 +: 4];
    endfunction

    task automatic wait_ms(input int ms);
        repeat (ms * MS) @(posedge clk);
    endtask

    // drive a contact to `v` after ~3 ms of random chatter
    task automatic bounce(input int pos, input logic v);
        int t_end;
        t_end = 3 * MS;
        while (t_end > 0) begin
            int d;
            d = 1 + ($urandom % (MS / 2 + 1));   // chatter interval
            contact[pos] = ~contact[pos];
            repeat (d) @(posedge clk);
            t_end -= d;
        end
        contact[pos] = v;
    endtask

    // ---------------- event monitor ----------------
    int n_events = 0;
    logic [3:0] last_code;
    int errors = 0;
    logic kv_d = 0;
    always @(posedge clk) begin
        kv_d <= key_valid;
        if (key_valid) begin
            n_events  <= n_events + 1;
            last_code <= key_code;
            if (kv_d) begin $display("ERROR: key_valid longer than 1 cycle"); errors++; end
        end
        // exactly one row low at a time
        if (!rst && !(rows_n == 4'b1110 || rows_n == 4'b1101 ||
                      rows_n == 4'b1011 || rows_n == 4'b0111)) begin
            $display("ERROR: illegal rows_n %b", rows_n); errors++;
        end
    end

    // press one key (with bounce), hold, release (with bounce); expect one event
    task automatic press_release(input int pos, input int hold_ms, input logic expect_event);
        int n0;
        n0 = n_events;
        bounce(pos, 1'b1);
        wait_ms(hold_ms);
        if (expect_event) begin
            if (n_events != n0 + 1)
                begin $display("ERROR: pos %0d: %0d events while held (expected 1)", pos, n_events - n0); errors++; end
            else if (last_code !== exp_code(pos))
                begin $display("ERROR: pos %0d: code %h expected %h", pos, last_code, exp_code(pos)); errors++; end
        end
        n0 = n_events;
        bounce(pos, 1'b0);
        wait_ms(40);
        if (n_events != n0 && expect_event)
            begin $display("ERROR: pos %0d: event on release", pos); errors++; end
    endtask

    int order [0:15];
    int n0;
    initial begin
        repeat (10) @(posedge clk);
        rst <= 0;
        wait_ms(30);
        if (n_events != 0) begin $display("ERROR: spurious event after reset"); errors++; end

        // 1) all 16 keys, in a shuffled order, with bounce, held 60 ms
        for (int i = 0; i < 16; i++) order[i] = i;
        for (int i = 15; i > 0; i--) begin
            int j, t;
            j = $urandom % (i + 1); t = order[i]; order[i] = order[j]; order[j] = t;
        end
        for (int i = 0; i < 16; i++) begin
            press_release(order[i], 60, 1'b1);
            $display("  key pos r%0d c%0d -> code %h %s", order[i] / 4, order[i] % 4, last_code,
                     (last_code === exp_code(order[i])) ? "ok" : "WRONG");
        end
        if (n_events != 16) begin $display("ERROR: %0d events for 16 presses", n_events); errors++; end

        // 2) long hold (300 ms) -> still exactly one event (no auto-repeat)
        n0 = n_events;
        press_release(5, 300, 1'b1);
        if (n_events != n0 + 1) begin $display("ERROR: auto-repeat detected"); errors++; end

        // 3) glitch shorter than debounce (8 ms incl. bounce) -> no event
        n0 = n_events;
        bounce(9, 1'b1); wait_ms(5); bounce(9, 1'b0); wait_ms(40);
        if (n_events != n0) begin $display("ERROR: short glitch produced an event"); errors++; end

        // 4) two keys pressed together -> ignored
        n0 = n_events;
        fork bounce(0, 1'b1); bounce(15, 1'b1); join
        wait_ms(60);
        fork bounce(0, 1'b0); bounce(15, 1'b0); join
        wait_ms(40);
        if (n_events != n0) begin $display("ERROR: simultaneous keys produced an event"); errors++; end

        // 5) hold key '1', then press '2' while '1' held -> only '1' reported;
        //    release '1' while '2' still held -> still nothing new
        n0 = n_events;
        bounce(8, 1'b1); wait_ms(40);
        bounce(9, 1'b1); wait_ms(40);
        bounce(8, 1'b0); wait_ms(40);
        bounce(9, 1'b0); wait_ms(40);
        if (n_events != n0 + 1 || last_code !== 4'h1)
            begin $display("ERROR: rollover handling: %0d events, last %h", n_events - n0, last_code); errors++; end

        // 6) after everything is released a normal press works again
        n0 = n_events;
        press_release(13, 40, 1'b1);   // '0'
        if (n_events != n0 + 1) begin $display("ERROR: no event after rollover test"); errors++; end

        $display("keypad_scanner: %0d events total, row slot = %0d clocks", n_events, MS);
        if (errors == 0) $display("ALL TESTS PASSED (tb_keypad_scanner)");
        else             $display("TEST FAILED (tb_keypad_scanner): %0d errors", errors);
        $finish;
    end
endmodule

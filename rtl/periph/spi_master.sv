// ============================================================================
// spi_master.sv - byte-wide, transmit-only SPI master, mode 0 (CPOL=0, CPHA=0)
// PG-16 calculator peripheral (used by st7735_text_ctrl)
// ----------------------------------------------------------------------------
// * MSB first. SCK idles low; MOSI changes while SCK is low and is sampled by
//   the slave on the rising SCK edge.
// * SCK frequency = f_clk / (2 * HALF_PERIOD).
//     HALF_PERIOD = 1 -> 13.5  MHz @ 27 MHz
//     HALF_PERIOD = 2 -> 6.75  MHz @ 27 MHz  (default; safe for ST7735,
//                                            write cycle min. 66 ns = 15 MHz)
// * Valid/ready byte interface: a byte is accepted in a cycle where
//   in_valid && in_ready. in_ready is high when idle AND during the very last
//   clock of the current byte, so a source that keeps in_valid asserted gets
//   seamless back-to-back bytes (no SCK gap between bytes).
// * `dc` is a sideband bit (ST7735 D/CX) registered together with the byte so
//   it is stable for the whole byte (the ST7735 samples D/CX on the 8th SCK
//   rising edge). It keeps its value after the byte has finished.
// * Chip select is NOT generated here - the user of this block drives it.
// * All outputs (sck, mosi, dc) come straight from flip-flops (glitch free).
// ============================================================================
`timescale 1ns / 1ps

module spi_master #(
    parameter int HALF_PERIOD = 2   // clocks per SCK half period (>= 1)
) (
    input  logic       clk,
    input  logic       rst,       // synchronous, active high
    input  logic       in_valid,
    input  logic [7:0] in_data,
    input  logic       in_dc,
    output logic       in_ready,
    output logic       sck,
    output logic       mosi,
    output logic       dc,
    output logic       busy       // a byte is being shifted out
);
    localparam int HP = (HALF_PERIOD < 1) ? 1 : HALF_PERIOD;
    localparam int DW = (HP > 1) ? $clog2(HP) : 1;

    logic [DW-1:0] div_cnt;   // clocks within the current SCK half period
    logic [2:0]    bit_cnt;   // bit being transmitted (0 = MSB)
    logic [7:0]    shreg;     // shreg[7] drives MOSI
    logic          phase;     // 0 = SCK low half, 1 = SCK high half
    logic          half_end;  // last clock of a half period
    logic          last_tick; // last clock of the whole byte
    logic          fire;

    assign half_end  = (div_cnt == DW'(HP - 1));
    assign last_tick = busy && phase && half_end && (bit_cnt == 3'd7);
    assign in_ready  = !busy || last_tick;
    assign fire      = in_valid && in_ready;

    assign sck  = phase;      // phase is only ever 1 while busy
    assign mosi = shreg[7];

    always_ff @(posedge clk) begin
        if (rst) begin
            busy    <= 1'b0;
            phase   <= 1'b0;
            div_cnt <= '0;
            bit_cnt <= '0;
            shreg   <= '0;
            dc      <= 1'b0;
        end else if (fire) begin
            // load a new byte (from idle or seamlessly after the last bit)
            busy    <= 1'b1;
            phase   <= 1'b0;
            div_cnt <= '0;
            bit_cnt <= '0;
            shreg   <= in_data;
            dc      <= in_dc;
        end else if (busy) begin
            if (half_end) begin
                div_cnt <= '0;
                if (!phase) begin
                    phase <= 1'b1;                 // rising edge: slave samples
                end else begin
                    phase <= 1'b0;                 // falling edge: next bit
                    if (bit_cnt == 3'd7) begin
                        busy <= 1'b0;
                    end else begin
                        bit_cnt <= bit_cnt + 3'd1;
                        shreg   <= {shreg[6:0], 1'b0};
                    end
                end
            end else begin
                div_cnt <= div_cnt + 1'b1;
            end
        end
    end

endmodule

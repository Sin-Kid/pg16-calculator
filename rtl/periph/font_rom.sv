// ============================================================================
// font_rom.sv - 8x8 character generator ROM, ASCII 0x20..0x7F
// PG-16 calculator peripheral (SPEC.md §6)
// ----------------------------------------------------------------------------
// * Data: font8x8_basic by Daniel Hepper (public domain), converted by
//   gen_font.py into font8x8.hex (768 bytes = 96 glyphs x 8 rows).
// * ROM address = (ascii - 0x20) * 8 + row  (row 0 = top line of the glyph).
// * Output byte: bit 7 = LEFTMOST pixel (x = 0) ... bit 0 = rightmost (x = 7),
//   i.e. pixel(x) = bits[7 - x].
// * SYNCHRONOUS read, latency 1 clock: ascii/row presented before rising edge
//   N appear on `bits` after edge N. (Maps to one Gowin BSRAM / block RAM.)
// * Characters outside 0x20..0x7F return 8'h00 (blank) as required by SPEC §6.
// * FONT_FILE is resolved by the simulator / synthesis tool relative to its
//   working directory - override it with the correct path when integrating.
// ============================================================================
`timescale 1ns / 1ps

module font_rom #(
    parameter FONT_FILE = "font8x8.hex"
) (
    input  logic       clk,
    input  logic [7:0] ascii,
    input  logic [2:0] row,
    output logic [7:0] bits
);
    logic [7:0] rom [0:767];
    initial $readmemh(FONT_FILE, rom);

    // printable range check and address computation (ascii - 0x20)
    logic       in_range;
    logic [6:0] glyph;
    logic [9:0] addr;
    assign in_range = (ascii >= 8'h20) && (ascii <= 8'h7F);
    assign glyph    = ascii[6:0] - 7'h20;     // 0..95 when in range
    assign addr     = {glyph, row};

    // Registered read of the ROM; the out-of-range blanking flag is pipelined
    // alongside so the ROM output itself stays a plain registered memory read
    // (keeps block-RAM inference simple).
    logic [7:0] rom_q;
    logic       in_range_q;
    always_ff @(posedge clk) begin
        rom_q      <= rom[addr];
        in_range_q <= in_range;
    end
    assign bits = in_range_q ? rom_q : 8'h00;

endmodule

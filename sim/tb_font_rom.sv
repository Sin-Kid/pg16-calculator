// tb_font_rom.sv - self-checking testbench for rtl/periph/font_rom.sv
// Checks the 1-clock read latency, bit order (bit 7 = leftmost pixel) against
// glyphs typed in from font8x8_basic, and blanking outside 0x20..0x7F.
`timescale 1ns / 1ps

module tb_font_rom;
    parameter FONT_FILE = "../rtl/periph/font8x8.hex";

    logic clk = 0;
    logic [7:0] ascii = 0, bits;
    logic [2:0] row = 0;
    always #18.5 clk = ~clk;

    font_rom #(.FONT_FILE(FONT_FILE)) dut (.*);

    int errors = 0;

    // reverse a font8x8_basic row (bit0 = left) to ROM order (bit7 = left)
    function automatic logic [7:0] rev(input logic [7:0] b);
        for (int i = 0; i < 8; i++) rev[i] = b[7 - i];
    endfunction

    task automatic chk(input logic [7:0] ch, input logic [63:0] glyph_src);
        for (int r = 0; r < 8; r++) begin
            @(negedge clk); ascii = ch; row = 3'(r);
            @(posedge clk); #1;                      // one clock latency
            if (bits !== rev(glyph_src[63 - 8 * r -: 8])) begin
                $display("ERROR: char %02h row %0d: %02h expected %02h",
                         ch, r, bits, rev(glyph_src[63 - 8 * r -: 8]));
                errors++;
            end
        end
    endtask

    task automatic show(input logic [7:0] ch);
        $display("  glyph '%c':", ch);
        for (int r = 0; r < 8; r++) begin
            string s;
            @(negedge clk); ascii = ch; row = 3'(r);
            @(posedge clk); #1;
            s = "";
            for (int x = 0; x < 8; x++) s = {s, bits[7 - x] ? "#" : "."};
            $display("    %s", s);
        end
    endtask

    initial begin
        // glyphs from font8x8_basic (row 0 first, bit0 = leftmost)
        chk("A", 64'h0C1E33333F333300);
        chk("0", 64'h3E63737B6F673E00);
        chk("+", 64'h000C0C3F0C0C0000);
        chk("=", 64'h00003F00003F0000);
        chk("~", 64'h6E3B000000000000);
        chk(" ", 64'h0);
        chk(8'h7F, 64'h0);
        // outside range -> blank
        chk(8'h00, 64'h0); chk(8'h1F, 64'h0); chk(8'h80, 64'h0);
        chk(8'hC1, 64'h0); chk(8'hFF, 64'h0);
        // latency: a change of address must not affect output until next edge
        @(negedge clk); ascii = "A"; row = 3'd2;
        @(posedge clk); #1;
        @(negedge clk); ascii = " "; #1;
        if (bits !== 8'hCC) begin $display("ERROR: output not registered"); errors++; end
        show("A");
        if (errors == 0) $display("ALL TESTS PASSED (tb_font_rom)");
        else             $display("TEST FAILED (tb_font_rom): %0d errors", errors);
        $finish;
    end
endmodule

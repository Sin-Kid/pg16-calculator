// tb_st7735_text_ctrl.sv - self-checking testbench for st7735_text_ctrl.sv
//
// A model of the ST7735 SPI slave captures every byte (CS framing, D/CX at
// the 8th SCK rising edge) and checks:
//   1. hardware reset pulse and wait time,
//   2. the init command/parameter bytes in order, and the delay gaps,
//   3. lcd_bl = 1 after init,
//   4. every frame = RAMWR + exactly 128*160*2 data bytes,
//   5. the cell 'A' (colour 1) at row 0 / col 0 against the font8x8_basic
//      bitmap typed in here, in yellow (0xFFE0) on black,
//   6. every pixel of frames 1 and 3 against a reference renderer
//      (text buffer + font8x8.hex + SPEC §6 palette),
//   7. a text buffer write during frame 2 shows up in frame 3.
// Frame 3 is written to sim/frame.ppm (plain PPM, 128x160) for viewing.
//
// Delays are scaled with DELAY_DIV = 1000 (1 ms = 27 clocks). The SPI clock
// is NOT scaled, so the measured frame period is the real hardware value.
`timescale 1ns / 1ps

module tb_st7735_text_ctrl;
    localparam int  CLK_HZ    = 27_000_000;
    localparam int  DELAY_DIV = 1000;
    localparam int  MS        = CLK_HZ / 1000 / DELAY_DIV;  // clocks per scaled ms
    localparam int  SPI_HP    = 2;                          // 6.75 MHz SCK
    localparam real TCLK      = 1.0e9 / CLK_HZ;
    localparam int  FRAME_BYTES = 128 * 160 * 2;
    parameter       FONT_FILE = "../rtl/periph/font8x8.hex";
    parameter       PPM_FILE  = "frame.ppm";

    logic clk = 0, rst = 1;
    logic tb_we = 0;
    logic [8:0]  tb_addr = 0;
    logic [11:0] tb_wdata = 0;
    logic lcd_sck, lcd_mosi, lcd_cs_n, lcd_dc, lcd_rst_n, lcd_bl;

    always #(TCLK / 2) clk = ~clk;

    st7735_text_ctrl #(
        .CLK_HZ(CLK_HZ), .DELAY_DIV(DELAY_DIV), .SPI_HALF_PERIOD(SPI_HP),
        .FONT_FILE(FONT_FILE)
    ) dut (.*);

    int errors = 0;
    int cyc = 0;
    always @(posedge clk) cyc <= cyc + 1;

    // ------------------------------------------------------------------
    // Expected init sequence (Adafruit ST7735R green tab: Rcmd1 + Rcmd2green
    // + Rcmd3, SLPOUT 120 ms, window 0..127 x 0..159).  {type, value}
    // type 0 = command, 1 = data, 2 = delay (ms), 3 = end
    // ------------------------------------------------------------------
    logic [9:0] exp_init [0:127];
    int n_exp = 0;
    task automatic C(input logic [7:0] v); exp_init[n_exp] = {2'd0, v}; n_exp++; endtask
    task automatic D(input logic [7:0] v); exp_init[n_exp] = {2'd1, v}; n_exp++; endtask
    task automatic W(input int ms);        exp_init[n_exp] = {2'd2, 8'(ms)}; n_exp++; endtask
    initial begin
        C(8'h01); W(150);                                  // SWRESET
        C(8'h11); W(120);                                  // SLPOUT
        C(8'hB1); D(8'h01); D(8'h2C); D(8'h2D);            // FRMCTR1
        C(8'hB2); D(8'h01); D(8'h2C); D(8'h2D);            // FRMCTR2
        C(8'hB3); D(8'h01); D(8'h2C); D(8'h2D);
                  D(8'h01); D(8'h2C); D(8'h2D);            // FRMCTR3
        C(8'hB4); D(8'h07);                                // INVCTR
        C(8'hC0); D(8'hA2); D(8'h02); D(8'h84);            // PWCTR1
        C(8'hC1); D(8'hC5);                                // PWCTR2
        C(8'hC2); D(8'h0A); D(8'h00);                      // PWCTR3
        C(8'hC3); D(8'h8A); D(8'h2A);                      // PWCTR4
        C(8'hC4); D(8'h8A); D(8'hEE);                      // PWCTR5
        C(8'hC5); D(8'h0E);                                // VMCTR1
        C(8'h20);                                          // INVOFF
        C(8'h36); D(8'hC8);                                // MADCTL
        C(8'h3A); D(8'h05);                                // COLMOD RGB565
        C(8'h2A); D(8'h00); D(8'h00); D(8'h00); D(8'h7F);  // CASET 0..127
        C(8'h2B); D(8'h00); D(8'h00); D(8'h00); D(8'h9F);  // RASET 0..159
        C(8'hE0); D(8'h02); D(8'h1c); D(8'h07); D(8'h12); D(8'h37); D(8'h32); D(8'h29); D(8'h2d);
                  D(8'h29); D(8'h25); D(8'h2B); D(8'h39); D(8'h00); D(8'h01); D(8'h03); D(8'h10);
        C(8'hE1); D(8'h03); D(8'h1d); D(8'h07); D(8'h06); D(8'h2E); D(8'h2C); D(8'h29); D(8'h2D);
                  D(8'h2E); D(8'h2E); D(8'h37); D(8'h3F); D(8'h00); D(8'h00); D(8'h02); D(8'h10);
        C(8'h13); W(10);                                   // NORON
        C(8'h29); W(100);                                  // DISPON
        exp_init[n_exp] = {2'd3, 8'h00};
    end

    // ------------------------------------------------------------------
    // Reference renderer
    // ------------------------------------------------------------------
    logic [7:0]  font [0:767];
    logic [11:0] tbm  [0:319];     // mirror of the text buffer
    initial begin
        $readmemh(FONT_FILE, font);
        for (int i = 0; i < 320; i++) tbm[i] = 12'h000;
    end

    function automatic logic [15:0] ref_pixel(input int x, input int y);
        logic [11:0] tcell;
        logic [7:0]  ch, bits;
        logic [2:0]  c;
        logic [15:0] fg, bg;
        tcell = tbm[(y / 8) * 16 + x / 8];
        ch   = tcell[7:0];
        c    = tcell[10:8];                 // index 8..15 = 0..7
        bits = (ch >= 8'h20 && ch <= 8'h7F) ? font[(ch - 8'h20) * 8 + y % 8] : 8'h00;
        case (c)
            3'd0: fg = 16'hFFFF; 3'd1: fg = 16'hFFE0; 3'd2: fg = 16'h07FF;
            3'd3: fg = 16'h07E0; 3'd4: fg = 16'hF800; 3'd5: fg = 16'hFD20;
            3'd6: fg = 16'h8410; default: fg = 16'h0000;
        endcase
        bg = (c == 3'd7) ? 16'hFFFF : 16'h0000;
        return bits[7 - x % 8] ? fg : bg;
    endfunction

    // ------------------------------------------------------------------
    // Text buffer writes (also update the mirror)
    // ------------------------------------------------------------------
    task automatic tbw(input int row, input int col, input logic [3:0] color, input logic [7:0] ch);
        @(negedge clk);
        tb_we = 1; tb_addr = 9'(row * 16 + col); tb_wdata = {color, ch};
        tbm[row * 16 + col] = {color, ch};
        @(negedge clk);
        tb_we = 0;
    endtask

    task automatic tbs(input int row, input int col, input logic [3:0] color, input string s);
        for (int i = 0; i < s.len(); i++) tbw(row, col + i, color, s[i]);
    endtask

    // ------------------------------------------------------------------
    // SPI slave model + protocol checker
    // ------------------------------------------------------------------
    logic [15:0] fbuf [0:128*160-1];
    int   nbit = 0, t_first = 0, t_prev_last = 0;
    logic [7:0] sh;
    int   phase = 0;           // 0 = init, 1 = wait RAMWR, 2 = in frame
    int   ii = 0;              // init index
    int   n_frames = 0, frame_bytes = 0, frames_checked = 0;
    int   t_ramwr_prev = -1, frame_period = 0;
    logic [7:0] hi_byte;
    int   frames_done = 0;

    task automatic frame_end;
        int bad;
        if (frame_bytes != FRAME_BYTES) begin
            $display("ERROR: frame %0d has %0d data bytes, expected %0d", n_frames, frame_bytes, FRAME_BYTES);
            errors++;
        end
        if (n_frames == 1 || n_frames == 3) begin
            bad = 0;
            for (int y = 0; y < 160; y++)
                for (int x = 0; x < 128; x++)
                    if (fbuf[y * 128 + x] !== ref_pixel(x, y)) begin
                        if (bad < 5) $display("ERROR: frame %0d pixel (%0d,%0d) = %04h expected %04h",
                                              n_frames, x, y, fbuf[y * 128 + x], ref_pixel(x, y));
                        bad++;
                    end
            if (bad) errors += bad;
            $display("frame %0d: %0d bytes, %0d pixel mismatches vs reference", n_frames, frame_bytes, bad);
            frames_checked++;
        end
        frames_done = n_frames;
    endtask

    task automatic handle_byte(input logic dc, input logic [7:0] b);
        case (phase)
            0: begin
                // delay entries: check the gap before this byte
                while (exp_init[ii][9:8] == 2'd2) begin
                    if (t_first - t_prev_last < int'(exp_init[ii][7:0]) * MS) begin
                        $display("ERROR: init delay %0d ms too short (%0d clocks)",
                                 exp_init[ii][7:0], t_first - t_prev_last);
                        errors++;
                    end
                    ii++;
                end
                if (exp_init[ii][9:8] == 2'd3) begin
                    // end of table: this byte must already be the first RAMWR
                    $display("init: %0d entries checked", ii);
                    phase = 1;
                    if (lcd_bl !== 1'b1) begin $display("ERROR: backlight off after init"); errors++; end
                end else begin
                    if ({dc, b} !== {exp_init[ii][8], exp_init[ii][7:0]}) begin
                        $display("ERROR: init byte %0d: got dc=%b %02h, expected dc=%b %02h",
                                 ii, dc, b, exp_init[ii][8], exp_init[ii][7:0]);
                        errors++;
                    end
                    ii++;
                end
            end
            default: ;
        endcase
        if (phase >= 1) begin
            if (dc == 1'b0) begin
                if (b !== 8'h2C) begin $display("ERROR: unexpected command %02h during refresh", b); errors++; end
                if (phase == 2) begin
                    $display("ERROR: RAMWR without CS framing"); errors++;
                    frame_end();
                end
                if (t_ramwr_prev >= 0) frame_period = t_first - t_ramwr_prev;
                t_ramwr_prev = t_first;
                n_frames++;
                frame_bytes = 0;
                phase = 2;
            end else begin
                if (phase != 2) begin $display("ERROR: pixel data before RAMWR"); errors++; end
                if (frame_bytes < FRAME_BYTES) begin
                    if (frame_bytes % 2 == 0) hi_byte = b;
                    else fbuf[frame_bytes / 2] = {hi_byte, b};
                end
                frame_bytes++;
            end
        end
    endtask

    always @(posedge lcd_sck) begin
        if (lcd_cs_n) begin
            $display("ERROR: SCK edge while CS high at %0t", $time); errors++;
        end else begin
            if (nbit == 0) t_first = cyc;
            sh = {sh[6:0], lcd_mosi};
            nbit++;
            if (nbit == 8) begin
                nbit = 0;
                handle_byte(lcd_dc, sh);       // D/CX sampled at 8th edge
                t_prev_last = cyc;
            end
        end
    end

    always @(posedge lcd_cs_n) begin
        if (!rst && nbit != 0) begin $display("ERROR: CS raised mid-byte"); errors++; end
        nbit = 0;
        if (phase == 2) begin
            frame_end();
            phase = 1;
        end
    end

    // reset pulse checks
    int t_rst_rise = -1, t_rst_fall = -1;
    initial begin
        @(negedge rst); t_rst_fall = cyc;
        @(posedge lcd_rst_n); t_rst_rise = cyc;
        $display("reset: lcd_rst_n low for %0d clocks (%0d ms scaled)", t_rst_rise - t_rst_fall, (t_rst_rise - t_rst_fall) / MS);
        if (t_rst_rise - t_rst_fall < 10 * MS) begin
            $display("ERROR: reset pulse only %0d clocks", t_rst_rise - t_rst_fall); errors++;
        end
        @(negedge lcd_cs_n);
        if (cyc - t_rst_rise < 120 * MS) begin
            $display("ERROR: only %0d clocks between reset release and first command", cyc - t_rst_rise); errors++;
        end
    end

    // ------------------------------------------------------------------
    // PPM dump
    // ------------------------------------------------------------------
    task automatic write_ppm(input string fname);
        int fd;
        logic [15:0] p;
        fd = $fopen(fname, "w");
        $fwrite(fd, "P3\n# st7735_text_ctrl frame capture (RGB565 -> RGB888)\n128 160\n255\n");
        for (int y = 0; y < 160; y++) begin
            for (int x = 0; x < 128; x++) begin
                p = fbuf[y * 128 + x];
                $fwrite(fd, "%0d %0d %0d ", {p[15:11], p[15:13]}, {p[10:5], p[10:9]}, {p[4:0], p[4:2]});
            end
            $fwrite(fd, "\n");
        end
        $fclose(fd);
        $display("wrote %s", fname);
    endtask

    // ------------------------------------------------------------------
    // Stimulus
    // ------------------------------------------------------------------
    logic [63:0] glyph_A = 64'h0C1E33333F333300;   // font8x8_basic 'A', bit0 = left

    initial begin
        int bad;
        repeat (10) @(posedge clk);
        rst <= 0;

        // screen content, written while the controller is still initialising
        tbs(0, 0, 4'd1, "A=PG-16 CALC");
        tbs(1, 0, 4'd6, "----------------");
        tbs(2, 0, 4'd0, "  12345+678");
        tbs(3, 0, 4'd3, "     = 13023");
        tbw(4, 0, 4'd7, 8'h01); tbw(4, 1, 4'd7, 8'h85);  // out of range -> blank (inverse bg)
        tbs(4, 3, 4'd9, "idx 9 = 1");                    // 8..15 alias 0..7
        tbs(5, 0, 4'd4, "ERR: DIV BY 0");
        tbs(6, 0, 4'd2, "MEM 3.14159");
        tbs(7, 0, 4'd5, "ORANGE FD20");
        tbs(9, 0, 4'd7, " INVERSE VIDEO  ");
        for (int i = 0; i < 96; i++) tbw(11 + i / 16, i % 16, 4'(i / 16), 8'(8'h20 + i));
        tbs(18, 0, 4'd0, "7 8 9 / 4 5 6 *");
        tbs(19, 0, 4'd3, "KEY: _");

        // ---- frame 1 ----
        wait (frames_done == 1);
        // cell (row 0, col 0) = 'A', colour 1: compare with typed-in bitmap
        bad = 0;
        for (int y = 0; y < 8; y++)
            for (int x = 0; x < 8; x++)
                if (fbuf[y * 128 + x] !== (glyph_A[63 - 8 * y - 7 + x] ? 16'hFFE0 : 16'h0000)) bad++;
        if (bad) begin $display("ERROR: 'A' cell has %0d wrong pixels", bad); errors += bad; end
        else     $display("cell (0,0) 'A' yellow-on-black matches font8x8_basic bitmap");
        for (int y = 0; y < 8; y++) begin
            string s; s = "";
            for (int x = 0; x < 8; x++)
                s = {s, (fbuf[y * 128 + x] == 16'hFFE0) ? "Y" : (fbuf[y * 128 + x] == 16'h0000 ? "." : "?")};
            $display("    %s", s);
        end

        // ---- frame 2: update text while it is being sent ----
        wait (n_frames == 2);
        repeat (1000) @(posedge clk);
        tbs(19, 0, 4'd3, "KEY: 7 PRESSED");
        tbw(0, 15, 4'd4, "*");

        // ---- frame 3: must show the update ----
        wait (frames_done == 3);
        write_ppm(PPM_FILE);
        repeat (100) @(posedge clk);

        if (frames_checked != 2) begin $display("ERROR: only %0d frames checked", frames_checked); errors++; end
        $display("frame period %0d clocks = %.2f ms -> %.2f frames/s at %0d MHz, SCK %.3f MHz",
                 frame_period, frame_period * 1.0e3 / CLK_HZ, real'(CLK_HZ) / frame_period,
                 CLK_HZ / 1_000_000, CLK_HZ / (2.0 * SPI_HP) / 1.0e6);
        if (errors == 0) $display("ALL TESTS PASSED (tb_st7735_text_ctrl)");
        else             $display("TEST FAILED (tb_st7735_text_ctrl): %0d errors", errors);
        $finish;
    end

    // watchdog
    initial begin
        #400ms;
        $display("TEST FAILED (tb_st7735_text_ctrl): timeout");
        $finish;
    end
endmodule

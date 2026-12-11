// ============================================================================
// st7735_text_ctrl.sv - 16x20 character text display on a 128x160 ST7735 TFT
// PG-16 calculator peripheral (SPEC.md §5 TEXTBUF, §6 colours, §9)
// ----------------------------------------------------------------------------
// Block structure
//
//   tb_we/tb_addr/tb_wdata ──► [text buffer RAM 320 x 12] ──► tb_q ──┐
//                                (sync read, 1 clk)                  │ascii,row
//                                                         [font_rom (1 clk)]
//                                                                    │bits
//   pixel generator (gx,gy) ── colour/palette (SPEC §6) ──► nxt pixel ─► cur
//                                                                    │ 2 bytes
//   init ROM (cmd/data/delay entries) ──► byte source mux ──► [spi_master]
//                                                              │
//                               lcd_sck, lcd_mosi, lcd_dc ◄────┘
//
// Sequence after rst:
//   1. Hardware reset: lcd_rst_n = 0 for 10 ms, then 1 and wait 120 ms.
//   2. Init ROM (Adafruit ST7735R "green tab" values, Rcmd1 + Rcmd2green +
//      Rcmd3): SWRESET (150 ms), SLPOUT (120 ms), FRMCTR1..3, INVCTR,
//      PWCTR1..5, VMCTR1, INVOFF, MADCTL, COLMOD = 0x05 (RGB565), CASET, RASET,
//      gamma, NORON (10 ms), DISPON (100 ms). lcd_bl goes to 1 afterwards.
//   3. Endless refresh: CS high for a few clocks, CS low, RAMWR (0x2C), then
//      128 x 160 pixels, row-major from the top-left, 2 bytes per pixel
//      (RGB565, high byte first) = 40960 data bytes per frame.
//
// Pixel (x, y), x = 0..127, y = 0..159:
//   cell  = textbuf[(y/8)*16 + x/8] = {color[3:0], ascii[7:0]}
//   on    = font(ascii, y%8)[7 - x%8]
//   pixel = on ? fg(color) : bg(color)   (bg black, except colour 7 = inverse)
//
// Throughput: the next pixel is computed (3 clocks) while the current one is
// shifted out (>= 32 clocks at 13.5 MHz SCK), and spi_master accepts the next
// byte on the last clock of the current one, so SCK runs without gaps for the
// whole frame. Frame time = (1 + 40960) * 8 * 2 * SPI_HALF_PERIOD clocks:
//   SPI_HALF_PERIOD = 2 (6.75 MHz SCK): 48.5 ms -> 20.6 frames/s  (default)
//   SPI_HALF_PERIOD = 1 (13.5 MHz SCK): 24.3 ms -> 41.2 frames/s
//
// Text buffer write port: tb_we writes tb_wdata to tb_addr (0..319) on the
// rising clock edge; addresses >= 320 are ignored. Writes may happen at any
// time; they appear on the screen within one frame. The RAM powers up as all
// zeros (= blank screen) via an initial block (FPGA BSRAM init / simulation).
//
// Parameters (all but CLK_HZ are extensions of the SPEC §9 interface and
// have hardware-correct defaults):
//   DELAY_DIV       divides every millisecond delay (simulation speed-up)
//   SPI_HALF_PERIOD SCK = CLK_HZ / (2 * SPI_HALF_PERIOD)
//   FONT_FILE       path of font8x8.hex for $readmemh
//   COL_OFS/ROW_OFS panel RAM offsets for CASET/RASET (some "green tab"
//                   panels need 2/1 - set if a garbage edge appears)
//   MADCTL_VAL      memory access control (0xC8 = Adafruit portrait, BGR)
// ============================================================================
`timescale 1ns / 1ps

module st7735_text_ctrl #(
    parameter int   CLK_HZ          = 27_000_000,
    parameter int   DELAY_DIV       = 1,
    parameter int   SPI_HALF_PERIOD = 2,
    parameter       FONT_FILE       = "font8x8.hex",
    parameter int   COL_OFS         = 0,
    parameter int   ROW_OFS         = 0,
    parameter [7:0] MADCTL_VAL      = 8'hC8
) (
    input  logic        clk,
    input  logic        rst,        // synchronous, active high
    // text buffer write port (from mmio)
    input  logic        tb_we,
    input  logic [8:0]  tb_addr,    // 0..319 = row*16 + col
    input  logic [11:0] tb_wdata,   // {color[3:0], ascii[7:0]}
    // ST7735 pins
    output logic        lcd_sck,
    output logic        lcd_mosi,
    output logic        lcd_cs_n,
    output logic        lcd_dc,     // 0 = command, 1 = data
    output logic        lcd_rst_n,
    output logic        lcd_bl      // backlight enable
);
    // ------------------------------------------------------------------
    // Constants
    // ------------------------------------------------------------------
    localparam int MS_RAW   = CLK_HZ / 1000 / DELAY_DIV;
    localparam int MS_TICKS = (MS_RAW < 1) ? 1 : MS_RAW;   // clocks per ms
    localparam int MW       = (MS_TICKS > 1) ? $clog2(MS_TICKS) : 1;

    localparam int RST_LOW_MS  = 10;    // hardware reset pulse
    localparam int RST_WAIT_MS = 120;   // wait after reset release
    localparam int CS_GAP      = 4;     // clocks CS stays high between frames

    localparam int W = 128, H = 160;

    localparam logic [7:0] CMD_RAMWR = 8'h2C;

    // init ROM entry = {type[1:0], value[7:0]}
    localparam logic [1:0] T_CMD = 2'd0;   // command byte (DC = 0)
    localparam logic [1:0] T_DAT = 2'd1;   // parameter byte (DC = 1)
    localparam logic [1:0] T_DLY = 2'd2;   // wait value[7:0] milliseconds
    localparam logic [1:0] T_END = 2'd3;   // end of table

    // ------------------------------------------------------------------
    // Init ROM: Adafruit ST7735R green tab (Rcmd1 + Rcmd2green + Rcmd3),
    // with SLPOUT delay = 120 ms and CASET/RASET 0..127 / 0..159 (+offsets).
    // ------------------------------------------------------------------
    function automatic logic [9:0] init_rom(input logic [6:0] i);
        case (i)
            7'd0  : init_rom = {T_CMD, 8'h01};  // SWRESET
            7'd1  : init_rom = {T_DLY, 8'd150};  // 150 ms
            7'd2  : init_rom = {T_CMD, 8'h11};  // SLPOUT  - sleep out
            7'd3  : init_rom = {T_DLY, 8'd120};  // 120 ms (datasheet min.)
            7'd4  : init_rom = {T_CMD, 8'hB1};  // FRMCTR1 - frame rate, normal mode
            7'd5  : init_rom = {T_DAT, 8'h01};
            7'd6  : init_rom = {T_DAT, 8'h2C};
            7'd7  : init_rom = {T_DAT, 8'h2D};
            7'd8  : init_rom = {T_CMD, 8'hB2};  // FRMCTR2 - frame rate, idle mode
            7'd9  : init_rom = {T_DAT, 8'h01};
            7'd10 : init_rom = {T_DAT, 8'h2C};
            7'd11 : init_rom = {T_DAT, 8'h2D};
            7'd12 : init_rom = {T_CMD, 8'hB3};  // FRMCTR3 - frame rate, partial mode
            7'd13 : init_rom = {T_DAT, 8'h01};
            7'd14 : init_rom = {T_DAT, 8'h2C};
            7'd15 : init_rom = {T_DAT, 8'h2D};
            7'd16 : init_rom = {T_DAT, 8'h01};
            7'd17 : init_rom = {T_DAT, 8'h2C};
            7'd18 : init_rom = {T_DAT, 8'h2D};
            7'd19 : init_rom = {T_CMD, 8'hB4};  // INVCTR  - no inversion
            7'd20 : init_rom = {T_DAT, 8'h07};
            7'd21 : init_rom = {T_CMD, 8'hC0};  // PWCTR1  - -4.6 V, auto mode
            7'd22 : init_rom = {T_DAT, 8'hA2};
            7'd23 : init_rom = {T_DAT, 8'h02};
            7'd24 : init_rom = {T_DAT, 8'h84};
            7'd25 : init_rom = {T_CMD, 8'hC1};  // PWCTR2  - VGH25/VGL
            7'd26 : init_rom = {T_DAT, 8'hC5};
            7'd27 : init_rom = {T_CMD, 8'hC2};  // PWCTR3  - opamp current small, boost freq
            7'd28 : init_rom = {T_DAT, 8'h0A};
            7'd29 : init_rom = {T_DAT, 8'h00};
            7'd30 : init_rom = {T_CMD, 8'hC3};  // PWCTR4  - BCLK/2
            7'd31 : init_rom = {T_DAT, 8'h8A};
            7'd32 : init_rom = {T_DAT, 8'h2A};
            7'd33 : init_rom = {T_CMD, 8'hC4};  // PWCTR5
            7'd34 : init_rom = {T_DAT, 8'h8A};
            7'd35 : init_rom = {T_DAT, 8'hEE};
            7'd36 : init_rom = {T_CMD, 8'hC5};  // VMCTR1
            7'd37 : init_rom = {T_DAT, 8'h0E};
            7'd38 : init_rom = {T_CMD, 8'h20};  // INVOFF  - don't invert display
            7'd39 : init_rom = {T_CMD, 8'h36};  // MADCTL  - row/col addr order, BGR
            7'd40 : init_rom = {T_DAT, MADCTL_VAL};
            7'd41 : init_rom = {T_CMD, 8'h3A};  // COLMOD  - 16-bit colour (RGB565)
            7'd42 : init_rom = {T_DAT, 8'h05};
            7'd43 : init_rom = {T_CMD, 8'h2A};  // CASET   - columns COL_OFS .. COL_OFS+127
            7'd44 : init_rom = {T_DAT, 8'h00};
            7'd45 : init_rom = {T_DAT, 8'(COL_OFS)};
            7'd46 : init_rom = {T_DAT, 8'h00};
            7'd47 : init_rom = {T_DAT, 8'(COL_OFS + 127)};
            7'd48 : init_rom = {T_CMD, 8'h2B};  // RASET   - rows ROW_OFS .. ROW_OFS+159
            7'd49 : init_rom = {T_DAT, 8'h00};
            7'd50 : init_rom = {T_DAT, 8'(ROW_OFS)};
            7'd51 : init_rom = {T_DAT, 8'h00};
            7'd52 : init_rom = {T_DAT, 8'(ROW_OFS + 159)};
            7'd53 : init_rom = {T_CMD, 8'hE0};  // GMCTRP1 - gamma (+)
            7'd54 : init_rom = {T_DAT, 8'h02};
            7'd55 : init_rom = {T_DAT, 8'h1C};
            7'd56 : init_rom = {T_DAT, 8'h07};
            7'd57 : init_rom = {T_DAT, 8'h12};
            7'd58 : init_rom = {T_DAT, 8'h37};
            7'd59 : init_rom = {T_DAT, 8'h32};
            7'd60 : init_rom = {T_DAT, 8'h29};
            7'd61 : init_rom = {T_DAT, 8'h2D};
            7'd62 : init_rom = {T_DAT, 8'h29};
            7'd63 : init_rom = {T_DAT, 8'h25};
            7'd64 : init_rom = {T_DAT, 8'h2B};
            7'd65 : init_rom = {T_DAT, 8'h39};
            7'd66 : init_rom = {T_DAT, 8'h00};
            7'd67 : init_rom = {T_DAT, 8'h01};
            7'd68 : init_rom = {T_DAT, 8'h03};
            7'd69 : init_rom = {T_DAT, 8'h10};
            7'd70 : init_rom = {T_CMD, 8'hE1};  // GMCTRN1 - gamma (-)
            7'd71 : init_rom = {T_DAT, 8'h03};
            7'd72 : init_rom = {T_DAT, 8'h1D};
            7'd73 : init_rom = {T_DAT, 8'h07};
            7'd74 : init_rom = {T_DAT, 8'h06};
            7'd75 : init_rom = {T_DAT, 8'h2E};
            7'd76 : init_rom = {T_DAT, 8'h2C};
            7'd77 : init_rom = {T_DAT, 8'h29};
            7'd78 : init_rom = {T_DAT, 8'h2D};
            7'd79 : init_rom = {T_DAT, 8'h2E};
            7'd80 : init_rom = {T_DAT, 8'h2E};
            7'd81 : init_rom = {T_DAT, 8'h37};
            7'd82 : init_rom = {T_DAT, 8'h3F};
            7'd83 : init_rom = {T_DAT, 8'h00};
            7'd84 : init_rom = {T_DAT, 8'h00};
            7'd85 : init_rom = {T_DAT, 8'h02};
            7'd86 : init_rom = {T_DAT, 8'h10};
            7'd87 : init_rom = {T_CMD, 8'h13};  // NORON   - normal display on
            7'd88 : init_rom = {T_DLY, 8'd10};  // 10 ms
            7'd89 : init_rom = {T_CMD, 8'h29};  // DISPON  - display on
            7'd90 : init_rom = {T_DLY, 8'd100};  // 100 ms
            7'd91 : init_rom = {T_END, 8'h00};  // end of table -> backlight on, start refresh
            default: init_rom = {T_END, 8'h00};
        endcase
    endfunction

    // ------------------------------------------------------------------
    // Palette (SPEC §6): colour index -> foreground / background RGB565
    // ------------------------------------------------------------------
    function automatic logic [15:0] pal_fg(input logic [3:0] c);
        case (c[2:0])
            3'd0: pal_fg = 16'hFFFF;  // white
            3'd1: pal_fg = 16'hFFE0;  // yellow
            3'd2: pal_fg = 16'h07FF;  // cyan
            3'd3: pal_fg = 16'h07E0;  // green
            3'd4: pal_fg = 16'hF800;  // red
            3'd5: pal_fg = 16'hFD20;  // orange
            3'd6: pal_fg = 16'h8410;  // grey
            default: pal_fg = 16'h0000;  // 7: inverse, black on white
        endcase
    endfunction

    function automatic logic [15:0] pal_bg(input logic [3:0] c);
        pal_bg = (c[2:0] == 3'd7) ? 16'hFFFF : 16'h0000;
    endfunction

    // ------------------------------------------------------------------
    // Text buffer RAM: 320 x 12, write port from CPU, sync read for display
    // ------------------------------------------------------------------
    logic [11:0] tbuf [0:319];
    logic [8:0]  tb_rd_addr;
    logic [11:0] tb_q;

    initial begin
        for (int i = 0; i < 320; i++) tbuf[i] = 12'h000;
    end

    always_ff @(posedge clk) begin
        if (tb_we && (tb_addr < 9'd320)) tbuf[tb_addr] <= tb_wdata;
        tb_q <= tbuf[tb_rd_addr];
    end

    // ------------------------------------------------------------------
    // Font ROM (1-clock read latency)
    // ------------------------------------------------------------------
    logic [7:0] gx;         // pixel being generated, 0..127
    logic [7:0] gy;         // 0..159
    logic [7:0] font_bits;

    font_rom #(.FONT_FILE(FONT_FILE)) u_font (
        .clk  (clk),
        .ascii(tb_q[7:0]),
        .row  (gy[2:0]),
        .bits (font_bits)
    );

    // ------------------------------------------------------------------
    // SPI master + byte source
    // ------------------------------------------------------------------
    logic       src_valid, src_dc, src_ready, spi_busy, spi_fire;
    logic [7:0] src_data;

    spi_master #(.HALF_PERIOD(SPI_HALF_PERIOD)) u_spi (
        .clk     (clk),
        .rst     (rst),
        .in_valid(src_valid),
        .in_data (src_data),
        .in_dc   (src_dc),
        .in_ready(src_ready),
        .sck     (lcd_sck),
        .mosi    (lcd_mosi),
        .dc      (lcd_dc),
        .busy    (spi_busy)
    );
    assign spi_fire = src_valid && src_ready;

    // ------------------------------------------------------------------
    // Main FSM
    // ------------------------------------------------------------------
    typedef enum logic [2:0] {
        S_RST_LOW,   // lcd_rst_n = 0
        S_RST_WAIT,  // wait after reset release
        S_INIT,      // walk the init ROM
        S_DELAY,     // millisecond delay from the init ROM
        S_GAP,       // CS high between frames, restart pixel generator
        S_RAMWR,     // send RAMWR command
        S_PIXELS     // stream one frame of pixel data
    } state_t;

    state_t      state;
    logic [6:0]  rom_idx;
    logic [9:0]  rom_e;
    logic [1:0]  rom_t;
    logic [7:0]  rom_v;
    assign rom_e = init_rom(rom_idx);
    assign rom_t = rom_e[9:8];
    assign rom_v = rom_e[7:0];

    // millisecond timer
    logic [MW-1:0] ms_cnt;
    logic [7:0]    dly_ms;      // remaining milliseconds
    logic          ms_tick;
    logic          dly_load;    // (re)start the delay timer with dly_val
    logic [7:0]    dly_val;
    assign ms_tick = (ms_cnt == MW'(MS_TICKS - 1));

    always_ff @(posedge clk) begin
        if (rst || dly_load) begin
            ms_cnt <= '0;
            dly_ms <= rst ? 8'(RST_LOW_MS) : dly_val;
        end else if (ms_tick) begin
            ms_cnt <= '0;
            if (dly_ms != 8'd0) dly_ms <= dly_ms - 8'd1;
        end else begin
            ms_cnt <= ms_cnt + 1'b1;
        end
    end

    // ---------------- pixel generator / feeder registers ----------------
    logic [1:0]  g_stage;     // 0: address, 1: tb_q valid, 2: font valid
    logic        gen_done;    // all pixels of the frame generated
    logic [3:0]  g_color;
    logic [15:0] nxt;         // prefetched next pixel
    logic        nxt_valid;
    logic [15:0] cur;         // pixel being transmitted
    logic        cur_valid;
    logic        byte_sel;    // 0: high byte next, 1: low byte next
    logic        pix_on;
    logic        gen_en;      // generator may run (frame in progress)
    logic        cur_free;    // cur is empty after this cycle
    logic [3:0]  gap_cnt;

    logic [7:0]  cur_byte;    // byte of cur to send next
    assign cur_byte   = byte_sel ? cur[7:0] : cur[15:8];
    assign tb_rd_addr = {gy[7:3], gx[6:3]};          // (y/8)*16 + x/8
    assign pix_on     = font_bits[3'd7 - gx[2:0]];
    assign gen_en     = (state == S_RAMWR) || (state == S_PIXELS);
    assign cur_free   = !cur_valid ||
                        (state == S_PIXELS && spi_fire && byte_sel);

    // byte source multiplexer
    always_comb begin
        src_valid = 1'b0;
        src_data  = 8'h00;
        src_dc    = 1'b0;
        case (state)
            S_INIT: begin
                src_valid = (rom_t == T_CMD) || (rom_t == T_DAT);
                src_data  = rom_v;
                src_dc    = (rom_t == T_DAT);
            end
            S_RAMWR: begin
                src_valid = 1'b1;
                src_data  = CMD_RAMWR;
                src_dc    = 1'b0;
            end
            S_PIXELS: begin
                src_valid = cur_valid;
                src_data  = cur_byte;
                src_dc    = 1'b1;
            end
            default: ;
        endcase
    end

    // delay timer control
    always_comb begin
        dly_load = 1'b0;
        dly_val  = 8'd0;
        if (state == S_RST_LOW && dly_ms == 8'd0) begin
            dly_load = 1'b1;  dly_val = 8'(RST_WAIT_MS);   // -> S_RST_WAIT
        end else if (state == S_INIT && rom_t == T_DLY && !spi_busy) begin
            dly_load = 1'b1;  dly_val = rom_v;              // -> S_DELAY
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            state     <= S_RST_LOW;
            rom_idx   <= '0;
            lcd_rst_n <= 1'b0;
            lcd_cs_n  <= 1'b1;
            lcd_bl    <= 1'b0;
            gap_cnt   <= '0;
            gx        <= '0;
            gy        <= '0;
            g_stage   <= '0;
            gen_done  <= 1'b0;
            g_color   <= '0;
            nxt       <= '0;
            nxt_valid <= 1'b0;
            cur       <= '0;
            cur_valid <= 1'b0;
            byte_sel  <= 1'b0;
        end else begin
            // ---------------- control FSM ----------------
            case (state)
                S_RST_LOW: begin
                    // the delay timer was loaded with RST_LOW_MS by rst
                    if (dly_ms == 8'd0) begin
                        lcd_rst_n <= 1'b1;      // timer reloaded: RST_WAIT_MS
                        state     <= S_RST_WAIT;
                    end
                end
                S_RST_WAIT: begin
                    if (dly_ms == 8'd0) begin
                        lcd_cs_n <= 1'b0;
                        state    <= S_INIT;
                    end
                end
                S_INIT: begin
                    case (rom_t)
                        T_CMD, T_DAT: if (spi_fire) rom_idx <= rom_idx + 7'd1;
                        T_DLY: if (!spi_busy) begin
                            rom_idx <= rom_idx + 7'd1;
                            state   <= S_DELAY;
                        end
                        default: if (!spi_busy) begin      // T_END
                            lcd_bl   <= 1'b1;
                            lcd_cs_n <= 1'b1;
                            gap_cnt  <= '0;
                            state    <= S_GAP;
                        end
                    endcase
                end
                S_DELAY: begin
                    if (dly_ms == 8'd0) state <= S_INIT;
                end
                S_GAP: begin
                    lcd_cs_n <= 1'b1;
                    gap_cnt  <= gap_cnt + 4'd1;
                    if (gap_cnt == 4'(CS_GAP - 1)) begin
                        lcd_cs_n <= 1'b0;
                        state    <= S_RAMWR;
                    end
                end
                S_RAMWR: begin
                    if (spi_fire) state <= S_PIXELS;
                end
                S_PIXELS: begin
                    if (gen_done && !nxt_valid && !cur_valid && !spi_busy) begin
                        lcd_cs_n <= 1'b1;
                        gap_cnt  <= '0;
                        state    <= S_GAP;
                    end
                end
                default: state <= S_RST_LOW;
            endcase

            // ---------------- pixel generator ----------------
            if (state == S_GAP) begin
                // restart at the top-left pixel for the next frame
                gx        <= '0;
                gy        <= '0;
                g_stage   <= 2'd0;
                gen_done  <= 1'b0;
                nxt_valid <= 1'b0;
                cur_valid <= 1'b0;
                byte_sel  <= 1'b0;
            end else if (gen_en) begin
                case (g_stage)
                    2'd0: if (!nxt_valid && !gen_done) g_stage <= 2'd1;
                    2'd1: begin
                        g_color <= tb_q[11:8];   // tb_q valid for (gx,gy)
                        g_stage <= 2'd2;
                    end
                    default: begin               // font_bits valid
                        nxt       <= pix_on ? pal_fg(g_color) : pal_bg(g_color);
                        nxt_valid <= 1'b1;
                        g_stage   <= 2'd0;
                        if (gx == 8'(W - 1)) begin
                            gx <= '0;
                            if (gy == 8'(H - 1)) gen_done <= 1'b1;
                            else                 gy <= gy + 8'd1;
                        end else begin
                            gx <= gx + 8'd1;
                        end
                    end
                endcase

                // ---------------- byte feeder ----------------
                if (state == S_PIXELS && spi_fire) begin
                    byte_sel <= ~byte_sel;
                    if (byte_sel) cur_valid <= 1'b0;   // low byte sent
                end
                // move the prefetched pixel into the transmit slot
                if (cur_free && nxt_valid) begin
                    cur       <= nxt;
                    cur_valid <= 1'b1;
                    nxt_valid <= 1'b0;
                end
            end
        end
    end

endmodule

// tb_soc.sv — full-system test: CPU + firmware + keypad + UART + ST7735 LCD.
// A behavioural keypad presses a key sequence, the UART line is decoded and
// compared with the expected text, and one LCD frame is captured to a .ppm.
`timescale 1ns/1ps
module tb_soc;
  // ---------------- configuration ----------------
  parameter string KEYS     = "125*17=";
  parameter string EXPECT   = "125*17=2125";   // CR LF is appended below
  parameter string PPM_FILE = "soc_frame.ppm";
  localparam int SIM_DIV  = 1000;          // shrink keypad/LCD delays
  localparam int HOLD     = 30_000;        // clocks a key is held / released

  logic clk = 0, rst = 1;
  always #18.5 clk = ~clk;                 // 27 MHz

  logic [3:0] rows_n, cols_n;
  logic lcd_sck, lcd_mosi, lcd_cs_n, lcd_dc, lcd_rst_n, lcd_bl, uart_tx_o, halted;
  logic [5:0] leds;

  soc_top #(.PROG("../sw/calc.hex"), .FONT_FILE("../rtl/periph/font8x8.hex"),
            .SIM_DIV(SIM_DIV)) dut (
    .clk, .rst, .kp_rows_n(rows_n), .kp_cols_n(cols_n),
    .lcd_sck, .lcd_mosi, .lcd_cs_n, .lcd_dc, .lcd_rst_n, .lcd_bl,
    .uart_tx_o, .leds, .halted);

  // ---------------- keypad model ----------------
  // layout: row0 7 8 9 /, row1 4 5 6 *, row2 1 2 3 -, row3 C 0 = +
  int pr = -1, pc = -1;                    // pressed row/col (-1 = none)
  // re-evaluated whenever the scanner changes rows or the pressed key changes
  for (genvar cc = 0; cc < 4; cc++) begin : g_cols
    assign cols_n[cc] = !((pc == cc) && (pr >= 0) && (rows_n[(pr < 0) ? 0 : pr] == 1'b0));
  end

  task automatic key_pos(input byte k, output int r, output int c);
    case (k)
      "7": begin r=0; c=0; end  "8": begin r=0; c=1; end  "9": begin r=0; c=2; end  "/": begin r=0; c=3; end
      "4": begin r=1; c=0; end  "5": begin r=1; c=1; end  "6": begin r=1; c=2; end  "*": begin r=1; c=3; end
      "1": begin r=2; c=0; end  "2": begin r=2; c=1; end  "3": begin r=2; c=2; end  "-": begin r=2; c=3; end
      "C": begin r=3; c=0; end  "0": begin r=3; c=1; end  "=": begin r=3; c=2; end  "+": begin r=3; c=3; end
      default: begin r=-1; c=-1; end
    endcase
  endtask

  // ---------------- UART decoder ----------------
  localparam int BIT = 234;                // 27e6 / 115200
  string uart_text = "";
  initial begin : uart_rx
    byte b;
    forever begin
      @(negedge uart_tx_o);
      repeat (BIT/2) @(posedge clk);
      for (int i = 0; i < 8; i++) begin
        repeat (BIT) @(posedge clk);
        b[i] = uart_tx_o;
      end
      repeat (BIT) @(posedge clk);         // stop bit
      uart_text = {uart_text, string'(b)};
    end
  end

  // ---------------- SPI / LCD frame capture ----------------
  logic [7:0] sh; int nbit = 0;
  bit   capture = 0, armed = 0, done_frame = 0;
  int   nbytes = 0;
  byte  frame [0:40959];
  always @(posedge lcd_sck) if (!lcd_cs_n) begin
    sh = {sh[6:0], lcd_mosi};
    nbit++;
    if (nbit == 8) begin
      nbit = 0;
      if (!lcd_dc) begin                   // command byte
        if (sh == 8'h2C && armed && !done_frame) begin capture = 1; nbytes = 0; end
      end else if (capture) begin
        frame[nbytes] = sh; nbytes++;
        if (nbytes == 40960) begin capture = 0; done_frame = 1; end
      end
    end
  end
  always @(posedge lcd_cs_n) nbit = 0;

  task automatic write_ppm();
    int fd; logic [15:0] px;
    fd = $fopen(PPM_FILE, "w");
    $fwrite(fd, "P3\n128 160\n255\n");
    for (int i = 0; i < 128*160; i++) begin
      px = {frame[2*i], frame[2*i+1]};
      $fwrite(fd, "%0d %0d %0d\n", {px[15:11], px[15:13]}, {px[10:5], px[10:9]}, {px[4:0], px[4:2]});
    end
    $fclose(fd);
  endtask

  // ---------------- stimulus ----------------
  string keys_s, exp_s;                           // Icarus can't index a string parameter
  initial begin
    int r, c;
    keys_s = KEYS;
    exp_s  = {EXPECT, string'(8'h0d), string'(8'h0a)};
    repeat (20) @(posedge clk);
    rst = 0;
    repeat (200_000) @(posedge clk);       // LCD init (shrunk) + firmware boot
    for (int i = 0; i < keys_s.len(); i++) begin
      key_pos(keys_s[i], r, c);
      pr = r; pc = c;
      $display("%t press %c", $time, keys_s[i]);
      repeat (HOLD) @(posedge clk);
      pr = -1; pc = -1;
      repeat (HOLD) @(posedge clk);
    end
    // wait for the UART line
    fork
      wait (uart_text.len() >= exp_s.len());
      begin repeat (2_000_000) @(posedge clk); end
    join_any
    disable fork;
    armed = 1;                             // capture the next complete frame
    fork
      wait (done_frame);
      begin repeat (4_000_000) @(posedge clk); end
    join_any
    disable fork;
    if (done_frame) write_ppm();

    $display("UART received: \"%s\" (len %0d, expected len %0d)", uart_text, uart_text.len(), exp_s.len());
    for (int i = 0; i < uart_text.len(); i++) if (uart_text[i] != exp_s[i]) $display("  diff @%0d: got %h exp %h", i, uart_text[i], exp_s[i]);
    if (uart_text == exp_s && done_frame && !halted)
      $display("ALL TESTS PASSED (keys \"%s\", frame -> %s)", KEYS, PPM_FILE);
    else
      $display("TEST FAILED: uart_ok=%0d frame=%0d halted=%0d",
               uart_text == exp_s, done_frame, halted);
    $finish;
  end
endmodule

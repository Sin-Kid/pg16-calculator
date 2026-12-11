// tangnano9k_top.sv
// Board wrapper for the Sipeed Tang Nano 9K.
//  - sys_clk: 27 MHz crystal
//  - btn_s1_n: on-board S1 button (active-low) used as reset
//  - LEDs on the Tang Nano are active-low, so they are inverted here
module tangnano9k_top #(
  parameter PROG      = "calc.hex",      // firmware image (from sw/asm.py)
  parameter FONT_FILE = "font8x8.hex",   // 8x8 font (from rtl/periph/gen_font.py)
  parameter SIM_DIV   = 1                // >1 only for gate-level simulation
) (
  input  logic       sys_clk,
  input  logic       btn_s1_n,
  inout  wire  [3:0] kp_rows_n,     // open-drain: driven low or released
  input  logic [3:0] kp_cols_n,
  output logic       lcd_sck, lcd_mosi, lcd_cs_n, lcd_dc, lcd_rst_n, lcd_bl,
  output logic       uart_tx_o,
  output logic [5:0] led_n
);
  // Power-on reset + synchronised button reset
  logic [3:0] por_cnt = 4'd0;
  logic [1:0] btn_sync = 2'b11;
  logic       rst;

  always_ff @(posedge sys_clk) begin
    btn_sync <= {btn_sync[0], btn_s1_n};
    if (por_cnt != 4'hF) por_cnt <= por_cnt + 4'd1;
  end
  assign rst = (por_cnt != 4'hF) | ~btn_sync[1];

  logic [5:0] leds;
  logic [3:0] rows_drive_n;
  // Open-drain rows: a pressed key between two rows can never short 0 V to 3.3 V.
  for (genvar i = 0; i < 4; i++) begin : g_rows
    assign kp_rows_n[i] = rows_drive_n[i] ? 1'bz : 1'b0;
  end
  logic       halted;

  soc_top #(.PROG(PROG), .FONT_FILE(FONT_FILE), .CLK_HZ(27_000_000), .SIM_DIV(SIM_DIV)) u_soc (
    .clk(sys_clk), .rst,
    .kp_rows_n(rows_drive_n), .kp_cols_n,
    .lcd_sck, .lcd_mosi, .lcd_cs_n, .lcd_dc, .lcd_rst_n, .lcd_bl,
    .uart_tx_o, .leds, .halted
  );

  assign led_n = ~leds;
endmodule

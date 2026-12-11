// soc_top.sv
// PG-16 calculator system-on-chip: CPU + memories + MMIO + peripherals.
module soc_top #(
  parameter        PROG   = "prog.hex",
  parameter int    CLK_HZ = 27_000_000,
  parameter        FONT_FILE = "font8x8.hex",
  parameter int    SIM_DIV = 1            // >1 only in simulation: shrinks keypad/LCD delays
) (
  input  logic       clk, rst,
  output logic [3:0] kp_rows_n,
  input  logic [3:0] kp_cols_n,
  output logic       lcd_sck, lcd_mosi, lcd_cs_n, lcd_dc, lcd_rst_n, lcd_bl,
  output logic       uart_tx_o,
  output logic [5:0] leds,
  output logic       halted
);
  // CPU buses
  logic [15:0] imem_addr, imem_data;
  logic [15:0] d_addr, d_wdata, d_rdata, dmem_rdata;
  logic        d_we, d_re, dmem_we, instr_retired;

  // Peripheral wires
  logic        tb_we;
  logic [8:0]  tb_addr;
  logic [11:0] tb_wdata;
  logic        key_valid;
  logic [3:0]  key_code;
  logic [7:0]  uart_data;
  logic        uart_start, uart_busy;

  cpu_core u_cpu (
    .clk, .rst,
    .imem_addr, .imem_data,
    .dmem_addr(d_addr), .dmem_wdata(d_wdata), .dmem_we(d_we), .dmem_re(d_re),
    .dmem_rdata(d_rdata),
    .halted, .instr_retired
  );

  instruction_memory #(.PROG(PROG)) u_imem (.addr(imem_addr), .data(imem_data));

  data_memory u_dmem (
    .clk, .addr(d_addr), .wdata(d_wdata), .we(dmem_we), .rdata(dmem_rdata)
  );

  mmio u_mmio (
    .clk, .rst,
    .addr(d_addr), .wdata(d_wdata), .we(d_we), .re(d_re), .rdata(d_rdata),
    .dmem_we, .dmem_rdata,
    .tb_we, .tb_addr, .tb_wdata,
    .key_valid, .key_code,
    .uart_data, .uart_start, .uart_busy,
    .leds
  );

  keypad_scanner #(.CLK_HZ(CLK_HZ), .SIM_DIV(SIM_DIV)) u_kp (
    .clk, .rst, .rows_n(kp_rows_n), .cols_n(kp_cols_n),
    .key_valid, .key_code
  );

  uart_tx #(.CLK_HZ(CLK_HZ), .BAUD(115_200)) u_uart (
    .clk, .rst, .data(uart_data), .start(uart_start), .tx(uart_tx_o), .busy(uart_busy)
  );

  st7735_text_ctrl #(.CLK_HZ(CLK_HZ), .DELAY_DIV(SIM_DIV), .FONT_FILE(FONT_FILE)) u_lcd (
    .clk, .rst, .tb_we, .tb_addr, .tb_wdata,
    .lcd_sck, .lcd_mosi, .lcd_cs_n, .lcd_dc, .lcd_rst_n, .lcd_bl
  );
endmodule

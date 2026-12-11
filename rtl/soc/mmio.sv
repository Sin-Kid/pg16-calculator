// mmio.sv
// Address decoder and memory-mapped I/O registers (see docs/SPEC.md §5).
//
//   0x0000-0x03FF  DMEM
//   0xF000-0xF13F  text buffer (write-only, forwarded to the LCD controller)
//   0xFF00 KEY_STATUS  0xFF01 KEY_DATA  0xFF02 LEDS
//   0xFF03 CYCLE_LO    0xFF04 CYCLE_HI  0xFF05 UART_TX  0xFF06 UART_STATUS
module mmio (
  input  logic        clk, rst,
  // CPU data port
  input  logic [15:0] addr,
  input  logic [15:0] wdata,
  input  logic        we,
  input  logic        re,
  output logic [15:0] rdata,
  // DMEM
  output logic        dmem_we,
  input  logic [15:0] dmem_rdata,
  // text buffer write port
  output logic        tb_we,
  output logic [8:0]  tb_addr,
  output logic [11:0] tb_wdata,
  // keypad
  input  logic        key_valid,
  input  logic [3:0]  key_code,
  // UART
  output logic [7:0]  uart_data,
  output logic        uart_start,
  input  logic        uart_busy,
  // LEDs
  output logic [5:0]  leds
);
  // ---------------- address decode ----------------
  logic sel_dmem, sel_tb, sel_io;
  assign sel_dmem = (addr[15:10] == 6'b000000);               // 0x0000-0x03FF
  assign sel_tb   = (addr >= 16'hF000) && (addr <= 16'hF13F);
  assign sel_io   = (addr[15:8] == 8'hFF);

  assign dmem_we  = we & sel_dmem;
  assign tb_we    = we & sel_tb;
  assign tb_addr  = addr[8:0];          // 0xF000 has zero low bits -> 0..319
  assign tb_wdata = wdata[11:0];

  // ---------------- keypad latch ----------------
  logic       key_pending;
  logic [3:0] key_reg;
  logic       key_read;
  assign key_read = re & sel_io & (addr[7:0] == 8'h01);

  always_ff @(posedge clk) begin
    if (rst) begin
      key_pending <= 1'b0;
      key_reg     <= 4'd0;
    end else if (key_valid) begin       // a new press wins over a read-clear
      key_pending <= 1'b1;
      key_reg     <= key_code;
    end else if (key_read) begin
      key_pending <= 1'b0;
    end
  end

  // ---------------- cycle counter ----------------
  logic [31:0] cycles;
  logic [15:0] cycle_hi_shadow;
  logic        cyc_lo_read;
  assign cyc_lo_read = re & sel_io & (addr[7:0] == 8'h03);

  always_ff @(posedge clk) begin
    if (rst) begin
      cycles          <= 32'd0;
      cycle_hi_shadow <= 16'd0;
    end else begin
      cycles <= cycles + 32'd1;
      if (cyc_lo_read) cycle_hi_shadow <= cycles[31:16];
    end
  end

  // ---------------- LEDs and UART ----------------
  always_ff @(posedge clk) begin
    if (rst) leds <= 6'd0;
    else if (we && sel_io && addr[7:0] == 8'h02) leds <= wdata[5:0];
  end

  assign uart_data  = wdata[7:0];
  assign uart_start = we & sel_io & (addr[7:0] == 8'h05) & ~uart_busy;

  // ---------------- read mux ----------------
  always_comb begin
    rdata = 16'h0000;
    if (sel_dmem) begin
      rdata = dmem_rdata;
    end else if (sel_io) begin
      case (addr[7:0])
        8'h00:   rdata = {15'd0, key_pending};
        8'h01:   rdata = {12'd0, key_reg};
        8'h03:   rdata = cycles[15:0];
        8'h04:   rdata = cycle_hi_shadow;
        8'h06:   rdata = {15'd0, uart_busy};
        default: rdata = 16'h0000;
      endcase
    end
  end
endmodule

// data_memory.sv
// 1K x 16 data RAM for the single-cycle core.
//
// Writes happen on the RISING edge (end of the store instruction's cycle).
// Reads are taken on the FALLING edge, so the data is ready in the second
// half of the same cycle. This lets a single-cycle core use a synchronous
// block RAM (Gowin BSRAM) instead of large LUT RAM. Requirement: the load
// address (register read + ALU add) must settle within half a clock period
// (18.5 ns at 27 MHz).
module data_memory #(
  parameter int DEPTH = 1024
) (
  input  logic        clk,
  input  logic [15:0] addr,
  input  logic [15:0] wdata,
  input  logic        we,
  output logic [15:0] rdata
);
  localparam int AW = $clog2(DEPTH);
  (* ram_style = "block" *) logic [15:0] ram [0:DEPTH-1];   // force Gowin BSRAM

  initial for (int i = 0; i < DEPTH; i++) ram[i] = 16'h0000;

  always_ff @(posedge clk) begin
    if (we) ram[addr[AW-1:0]] <= wdata;
  end

  always_ff @(negedge clk) begin
    rdata <= ram[addr[AW-1:0]];
  end
endmodule

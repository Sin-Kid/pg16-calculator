// ============================================================================
// register_file.sv -- 8 x 16-bit register file
//
//  * r0 is hard-wired to zero: reads of r0 return 0, writes to r0 are dropped.
//  * Two asynchronous (combinational) read ports.
//  * One synchronous write port (rising edge of clk).
//  * Synchronous active-high reset clears r1..r7 (makes simulation
//    deterministic; costs only a few LUTs on the FPGA).
//
// Only r1..r7 are physically stored (7 x 16 flip-flops); r0 has no storage.
// ============================================================================
module register_file (
  input  logic        clk,
  input  logic        rst,
  // read port A
  input  logic [2:0]  ra_addr,
  output logic [15:0] ra_data,
  // read port B
  input  logic [2:0]  rb_addr,
  output logic [15:0] rb_data,
  // write port
  input  logic        we,
  input  logic [2:0]  wa_addr,
  input  logic [15:0] wa_data
);

  logic [15:0] regs [1:7];

  // ---- synchronous write / reset ------------------------------------------
  always_ff @(posedge clk) begin
    if (rst) begin
      for (int i = 1; i < 8; i++) regs[i] <= 16'd0;
    end else if (we && (wa_addr != 3'd0)) begin
      regs[wa_addr] <= wa_data;     // wa_addr is 1..7 here
    end
  end

  // ---- asynchronous reads (r0 reads as zero) -------------------------------
  always_comb begin
    case (ra_addr)
      3'd1:    ra_data = regs[1];
      3'd2:    ra_data = regs[2];
      3'd3:    ra_data = regs[3];
      3'd4:    ra_data = regs[4];
      3'd5:    ra_data = regs[5];
      3'd6:    ra_data = regs[6];
      3'd7:    ra_data = regs[7];
      default: ra_data = 16'd0;     // r0
    endcase
    case (rb_addr)
      3'd1:    rb_data = regs[1];
      3'd2:    rb_data = regs[2];
      3'd3:    rb_data = regs[3];
      3'd4:    rb_data = regs[4];
      3'd5:    rb_data = regs[5];
      3'd6:    rb_data = regs[6];
      3'd7:    rb_data = regs[7];
      default: rb_data = 16'd0;     // r0
    endcase
  end

endmodule

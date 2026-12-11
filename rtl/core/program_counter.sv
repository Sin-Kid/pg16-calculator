// ============================================================================
// program_counter.sv -- 16-bit PC register
//
// Resets synchronously to 0x0000.  Loads next_pc on each rising clock edge
// when 'en' is high; holds its value when 'en' is low (used for HALT).
// ============================================================================
module program_counter (
  input  logic        clk,
  input  logic        rst,
  input  logic        en,        // 1 = advance to next_pc
  input  logic [15:0] next_pc,
  output logic [15:0] pc
);

  always_ff @(posedge clk) begin
    if (rst)     pc <= 16'h0000;
    else if (en) pc <= next_pc;
  end

endmodule

// ============================================================================
// alu.sv -- PG-16 arithmetic/logic unit (purely combinational)
//
// Operation select uses the same 3-bit encoding as the R-type funct field
// (SPEC section 4), so R-type instructions can drive alu_op straight from
// funct.  Other instructions that need an addition (ADDI, LOAD, STORE, JALR
// target is computed elsewhere) are given ALU_ADD by the control unit.
// ============================================================================
module alu (
  input  logic [15:0] a,        // operand A (rs1)
  input  logic [15:0] b,        // operand B (rs2 or sign-extended immediate)
  input  logic [2:0]  alu_op,   // operation select (see localparams)
  output logic [15:0] y         // result
);

  // Operation codes == R-type funct encodings
  localparam logic [2:0] ALU_ADD = 3'b000;
  localparam logic [2:0] ALU_SUB = 3'b001;
  localparam logic [2:0] ALU_AND = 3'b010;
  localparam logic [2:0] ALU_OR  = 3'b011;
  localparam logic [2:0] ALU_XOR = 3'b100;
  localparam logic [2:0] ALU_SLL = 3'b101;
  localparam logic [2:0] ALU_SRL = 3'b110;
  localparam logic [2:0] ALU_SLT = 3'b111;

  logic [3:0] shamt;            // shift amount = low 4 bits of operand B
  assign shamt = b[3:0];

  always_comb begin
    case (alu_op)
      ALU_ADD: y = a + b;
      ALU_SUB: y = a - b;
      ALU_AND: y = a & b;
      ALU_OR:  y = a | b;
      ALU_XOR: y = a ^ b;
      ALU_SLL: y = a << shamt;
      ALU_SRL: y = a >> shamt;                  // logical (zero fill)
      ALU_SLT: y = ($signed(a) < $signed(b)) ? 16'd1 : 16'd0;
      default: y = 16'd0;
    endcase
  end

endmodule

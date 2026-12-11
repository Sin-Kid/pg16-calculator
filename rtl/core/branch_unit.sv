// ============================================================================
// branch_unit.sv -- next-PC selection (combinational)
//
//   BEQ  taken if rd == rs1 : PC = PC + 1 + sext(imm6)
//   BNE  taken if rd != rs1 : PC = PC + 1 + sext(imm6)
//   JMP / JAL               : PC = PC + 1 + sext(imm12)
//   JALR                    : PC = rs1 + sext(imm6)
//   otherwise               : PC = PC + 1
//
// All offsets are relative to PC+1 (SPEC section 4).  HALT is handled by
// the PC enable in cpu_core, not here.
// ============================================================================
module branch_unit (
  input  logic [15:0] pc,
  input  logic [15:0] rs1_val,     // register port A (rs1 field)
  input  logic [15:0] rd_val,      // register port B (rd field for branches)
  input  logic [15:0] imm6_sext,
  input  logic [15:0] imm12_sext,
  input  logic        is_beq,
  input  logic        is_bne,
  input  logic        is_jrel,
  input  logic        is_jalr,
  output logic [15:0] pc_plus1,
  output logic [15:0] next_pc,
  output logic        taken        // 1 when control flow is redirected
);

  logic eq;

  always_comb begin
    pc_plus1 = pc + 16'd1;
    eq       = (rd_val == rs1_val);
    taken    = (is_beq & eq) | (is_bne & ~eq) | is_jrel | is_jalr;

    if (is_jalr)
      next_pc = rs1_val + imm6_sext;
    else if (is_jrel)
      next_pc = pc_plus1 + imm12_sext;
    else if ((is_beq & eq) | (is_bne & ~eq))
      next_pc = pc_plus1 + imm6_sext;
    else
      next_pc = pc_plus1;
  end

endmodule

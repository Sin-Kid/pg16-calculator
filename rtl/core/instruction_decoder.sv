// ============================================================================
// instruction_decoder.sv -- split a 16-bit instruction into its fields and
// produce the sign/zero-extended immediates used by the datapath.
//
//   R-type:  [15:12]=0000 [11:9]=rd [8:6]=rs1 [5:3]=rs2 [2:0]=funct
//   I-type:  [15:12]=op   [11:9]=rd [8:6]=rs1 [5:0]=imm6  (signed)
//   M-type:  [15:12]=op   [11:9]=rd [8:0]=imm9            (signed for MOVI)
//   J-type:  [15:12]=op   [11:0]=imm12                    (signed)
//
// Purely combinational; every field is always produced and the control unit
// decides which ones are meaningful for the current opcode.
// ============================================================================
module instruction_decoder (
  input  logic [15:0] instr,
  output logic [3:0]  opcode,
  output logic [2:0]  rd,
  output logic [2:0]  rs1,
  output logic [2:0]  rs2,
  output logic [2:0]  funct,
  output logic [15:0] imm6_sext,   // I-type: sext(imm6)
  output logic [15:0] imm9_sext,   // MOVI:   sext(imm9)
  output logic [15:0] imm12_sext,  // J-type: sext(imm12)
  output logic [7:0]  imm8         // LUI/LLI: imm9[7:0]
);

  // Continuous assignments (bit-slices of the instruction word).
  assign opcode     = instr[15:12];
  assign rd         = instr[11:9];
  assign rs1        = instr[8:6];
  assign rs2        = instr[5:3];
  assign funct      = instr[2:0];
  assign imm6_sext  = {{10{instr[5]}},  instr[5:0]};
  assign imm9_sext  = {{7{instr[8]}},   instr[8:0]};
  assign imm12_sext = {{4{instr[11]}},  instr[11:0]};
  assign imm8       = instr[7:0];

endmodule

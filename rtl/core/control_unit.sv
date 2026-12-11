// ============================================================================
// control_unit.sv -- main decoder: opcode/funct -> datapath control signals
//
// Purely combinational.  Reserved opcodes (1100..1110) decode to a NOP
// (all write enables low, PC advances normally).
//
// Write-back source select (wb_sel) encoding -- MUST match cpu_core.sv:
//   WB_ALU  = 3'd0  ALU result                (R-type, ADDI)
//   WB_MEM  = 3'd1  dmem_rdata                (LOAD)
//   WB_PC1  = 3'd2  PC + 1                    (JAL, JALR)
//   WB_IMM9 = 3'd3  sext(imm9)                (MOVI)
//   WB_LUI  = 3'd4  {imm8, 8'h00}             (LUI)
//   WB_LLI  = 3'd5  {rd[15:8], imm8}          (LLI)
// ============================================================================
module control_unit (
  input  logic [3:0] opcode,
  input  logic [2:0] funct,
  output logic       reg_we,      // write the register file this cycle
  output logic       wa_r7,       // 1: write address is r7 (JAL), 0: rd field
  output logic       rb_is_rd,    // 1: read port B addresses the rd field
                                  //    (STORE data, BEQ/BNE, LLI); 0: rs2 field
  output logic       alu_b_imm,   // 1: ALU operand B = sext(imm6), 0: reg port B
  output logic [2:0] alu_op,      // ALU operation (funct encoding)
  output logic [2:0] wb_sel,      // write-back source select (see header)
  output logic       mem_we,      // STORE
  output logic       mem_re,      // LOAD
  output logic       is_beq,
  output logic       is_bne,
  output logic       is_jrel,     // JMP or JAL: PC = PC+1+sext(imm12)
  output logic       is_jalr,
  output logic       is_halt
);

  // ---- opcode map (SPEC section 4) -----------------------------------------
  typedef enum logic [3:0] {
    OP_RTYPE = 4'b0000,
    OP_ADDI  = 4'b0001,
    OP_LOAD  = 4'b0010,
    OP_STORE = 4'b0011,
    OP_BEQ   = 4'b0100,
    OP_BNE   = 4'b0101,
    OP_JALR  = 4'b0110,
    OP_MOVI  = 4'b0111,
    OP_LUI   = 4'b1000,
    OP_LLI   = 4'b1001,
    OP_JMP   = 4'b1010,
    OP_JAL   = 4'b1011,
    OP_RSV0  = 4'b1100,   // reserved -> NOP
    OP_RSV1  = 4'b1101,   // reserved -> NOP
    OP_RSV2  = 4'b1110,   // reserved -> NOP
    OP_HALT  = 4'b1111
  } opcode_t;

  localparam logic [2:0] WB_ALU  = 3'd0;
  localparam logic [2:0] WB_MEM  = 3'd1;
  localparam logic [2:0] WB_PC1  = 3'd2;
  localparam logic [2:0] WB_IMM9 = 3'd3;
  localparam logic [2:0] WB_LUI  = 3'd4;
  localparam logic [2:0] WB_LLI  = 3'd5;

  localparam logic [2:0] ALU_ADD = 3'b000;

  always_comb begin
    // Safe defaults = NOP
    reg_we    = 1'b0;
    wa_r7     = 1'b0;
    rb_is_rd  = 1'b0;
    alu_b_imm = 1'b0;
    alu_op    = ALU_ADD;
    wb_sel    = WB_ALU;
    mem_we    = 1'b0;
    mem_re    = 1'b0;
    is_beq    = 1'b0;
    is_bne    = 1'b0;
    is_jrel   = 1'b0;
    is_jalr   = 1'b0;
    is_halt   = 1'b0;

    case (opcode)
      OP_RTYPE: begin                    // rd = rs1 <funct> rs2
        reg_we = 1'b1;
        alu_op = funct;
      end
      OP_ADDI: begin                     // rd = rs1 + sext(imm6)
        reg_we    = 1'b1;
        alu_b_imm = 1'b1;
      end
      OP_LOAD: begin                     // rd = MEM[rs1 + sext(imm6)]
        reg_we    = 1'b1;
        alu_b_imm = 1'b1;
        wb_sel    = WB_MEM;
        mem_re    = 1'b1;
      end
      OP_STORE: begin                    // MEM[rs1 + sext(imm6)] = rd
        alu_b_imm = 1'b1;
        rb_is_rd  = 1'b1;                // store data comes from rd field
        mem_we    = 1'b1;
      end
      OP_BEQ: begin                      // compare rd (port B) with rs1 (port A)
        rb_is_rd = 1'b1;
        is_beq   = 1'b1;
      end
      OP_BNE: begin
        rb_is_rd = 1'b1;
        is_bne   = 1'b1;
      end
      OP_JALR: begin                     // rd = PC+1; PC = rs1 + sext(imm6)
        reg_we  = 1'b1;
        wb_sel  = WB_PC1;
        is_jalr = 1'b1;
      end
      OP_MOVI: begin                     // rd = sext(imm9)
        reg_we = 1'b1;
        wb_sel = WB_IMM9;
      end
      OP_LUI: begin                      // rd = {imm8, 8'h00}
        reg_we = 1'b1;
        wb_sel = WB_LUI;
      end
      OP_LLI: begin                      // rd = {rd[15:8], imm8}
        reg_we   = 1'b1;
        rb_is_rd = 1'b1;                 // need old rd value
        wb_sel   = WB_LLI;
      end
      OP_JMP: begin                      // PC = PC+1+sext(imm12)
        is_jrel = 1'b1;
      end
      OP_JAL: begin                      // r7 = PC+1; PC = PC+1+sext(imm12)
        reg_we  = 1'b1;
        wa_r7   = 1'b1;
        wb_sel  = WB_PC1;
        is_jrel = 1'b1;
      end
      OP_HALT: begin
        is_halt = 1'b1;
      end
      default: ;                         // reserved opcodes: NOP
    endcase
  end

endmodule

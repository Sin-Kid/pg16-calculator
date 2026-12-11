// ============================================================================
// cpu_core.sv -- PG-16 single-cycle CPU core (top level)
//
// Every instruction is fetched, decoded, executed and written back in one
// clock cycle.  IMEM and the data bus are read combinationally; register
// file, PC and data-memory writes happen on the rising edge.
//
//   imem_addr = PC ---> imem_data ---> decoder ---> control
//                                 |                    |
//                     regfile (A=rs1, B=rs2|rd) ---> ALU ---> dmem_addr
//                                 |                    |
//                     branch_unit (next PC)      write-back mux ---> regfile
//
// HALT: when a HALT instruction executes, it retires (instr_retired = 1 for
// that cycle) and the sticky 'halted' flag is set on the same clock edge.
// From then on the PC is frozen, no register/memory writes or reads are
// issued, instr_retired = 0 and halted = 1 until rst.
// ============================================================================
module cpu_core (
  input  logic        clk, rst,
  // instruction port (combinational read)
  output logic [15:0] imem_addr,
  input  logic [15:0] imem_data,
  // data port (combinational read, write on rising edge when dmem_we)
  output logic [15:0] dmem_addr,
  output logic [15:0] dmem_wdata,
  output logic        dmem_we,
  output logic        dmem_re,      // 1 during a LOAD (needed for KEY_DATA read-clear)
  input  logic [15:0] dmem_rdata,
  output logic        halted,
  output logic        instr_retired // 1 for each executed instruction (for CPI counters)
);

  // Write-back select encoding -- MUST match control_unit.sv
  localparam logic [2:0] WB_ALU  = 3'd0;
  localparam logic [2:0] WB_MEM  = 3'd1;
  localparam logic [2:0] WB_PC1  = 3'd2;
  localparam logic [2:0] WB_IMM9 = 3'd3;
  localparam logic [2:0] WB_LUI  = 3'd4;
  localparam logic [2:0] WB_LLI  = 3'd5;

  // ---------------------------------------------------------------- signals
  logic [15:0] pc, pc_plus1, next_pc;
  logic        br_taken;

  logic [3:0]  opcode;
  logic [2:0]  rd, rs1, rs2, funct;
  logic [15:0] imm6_sext, imm9_sext, imm12_sext;
  logic [7:0]  imm8;

  logic        reg_we, wa_r7, rb_is_rd, alu_b_imm;
  logic [2:0]  alu_op, wb_sel;
  logic        mem_we, mem_re;
  logic        is_beq, is_bne, is_jrel, is_jalr, is_halt;

  logic [2:0]  rb_addr, wa_addr;
  logic [15:0] ra_data, rb_data;
  logic [15:0] alu_b, alu_y;
  logic [15:0] wb_data;

  logic        halted_q;   // sticky halt flag
  logic        active;     // 1 when the current instruction really executes

  // Core executes an instruction every cycle unless in reset or halted.
  assign active = ~rst & ~halted_q;

  // ---------------------------------------------------------------- fetch
  program_counter u_pc (
    .clk     (clk),
    .rst     (rst),
    .en      (active & ~is_halt),   // HALT freezes PC on its own address
    .next_pc (next_pc),
    .pc      (pc)
  );

  assign imem_addr = pc;

  // ---------------------------------------------------------------- decode
  instruction_decoder u_dec (
    .instr      (imem_data),
    .opcode     (opcode),
    .rd         (rd),
    .rs1        (rs1),
    .rs2        (rs2),
    .funct      (funct),
    .imm6_sext  (imm6_sext),
    .imm9_sext  (imm9_sext),
    .imm12_sext (imm12_sext),
    .imm8       (imm8)
  );

  control_unit u_ctrl (
    .opcode    (opcode),
    .funct     (funct),
    .reg_we    (reg_we),
    .wa_r7     (wa_r7),
    .rb_is_rd  (rb_is_rd),
    .alu_b_imm (alu_b_imm),
    .alu_op    (alu_op),
    .wb_sel    (wb_sel),
    .mem_we    (mem_we),
    .mem_re    (mem_re),
    .is_beq    (is_beq),
    .is_bne    (is_bne),
    .is_jrel   (is_jrel),
    .is_jalr   (is_jalr),
    .is_halt   (is_halt)
  );

  // ---------------------------------------------------------------- registers
  // Port A always reads rs1.  Port B reads rs2 for R-type, otherwise the rd
  // field (STORE source data, BEQ/BNE comparand, LLI old value).
  assign rb_addr = rb_is_rd ? rd : rs2;
  assign wa_addr = wa_r7 ? 3'd7 : rd;

  register_file u_rf (
    .clk     (clk),
    .rst     (rst),
    .ra_addr (rs1),
    .ra_data (ra_data),
    .rb_addr (rb_addr),
    .rb_data (rb_data),
    .we      (reg_we & active),
    .wa_addr (wa_addr),
    .wa_data (wb_data)
  );

  // ---------------------------------------------------------------- execute
  assign alu_b = alu_b_imm ? imm6_sext : rb_data;

  alu u_alu (
    .a      (ra_data),
    .b      (alu_b),
    .alu_op (alu_op),
    .y      (alu_y)
  );

  branch_unit u_br (
    .pc         (pc),
    .rs1_val    (ra_data),
    .rd_val     (rb_data),
    .imm6_sext  (imm6_sext),
    .imm12_sext (imm12_sext),
    .is_beq     (is_beq),
    .is_bne     (is_bne),
    .is_jrel    (is_jrel),
    .is_jalr    (is_jalr),
    .pc_plus1   (pc_plus1),
    .next_pc    (next_pc),
    .taken      (br_taken)
  );

  // ---------------------------------------------------------------- memory
  assign dmem_addr  = alu_y;            // rs1 + sext(imm6) for LOAD/STORE
  assign dmem_wdata = rb_data;          // rd field value for STORE
  assign dmem_we    = mem_we & active;
  assign dmem_re    = mem_re & active;

  // ---------------------------------------------------------------- write-back
  logic [7:0] rd_hi;                    // old rd[15:8] for LLI
  assign rd_hi = rb_data[15:8];

  always_comb begin
    case (wb_sel)
      WB_ALU:  wb_data = alu_y;
      WB_MEM:  wb_data = dmem_rdata;
      WB_PC1:  wb_data = pc_plus1;
      WB_IMM9: wb_data = imm9_sext;
      WB_LUI:  wb_data = {imm8, 8'h00};
      WB_LLI:  wb_data = {rd_hi, imm8};
      default: wb_data = alu_y;
    endcase
  end

  // ---------------------------------------------------------------- halt
  always_ff @(posedge clk) begin
    if (rst)                   halted_q <= 1'b0;
    else if (active & is_halt) halted_q <= 1'b1;
  end

  assign halted        = halted_q;
  assign instr_retired = active;

endmodule

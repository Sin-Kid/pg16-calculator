// ============================================================================
// tb_cpu_core.sv -- self-checking testbench for cpu_core (single-cycle)
//
// Contains its own behavioural IMEM (loaded from core_test.hex) and a
// 1K x 16 DMEM.  Expected results come from files produced by
// gen_core_test.py:
//   core_expected.hex : {addr, value} DMEM words to check, FFFFFFFF = end
//   core_meta.hex     : retired / LOAD / STORE counts, HALT PC, final r1..r7,
//                       program length
//
// Run from the sim/ directory (see Makefile target 'core').
// ============================================================================
module tb_cpu_core;

  // ------------------------------------------------------------ DUT signals
  logic        clk = 1'b0;
  logic        rst = 1'b1;
  logic [15:0] imem_addr, imem_data;
  logic [15:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic        dmem_we, dmem_re;
  logic        halted, instr_retired;

  cpu_core dut (
    .clk          (clk),
    .rst          (rst),
    .imem_addr    (imem_addr),
    .imem_data    (imem_data),
    .dmem_addr    (dmem_addr),
    .dmem_wdata   (dmem_wdata),
    .dmem_we      (dmem_we),
    .dmem_re      (dmem_re),
    .dmem_rdata   (dmem_rdata),
    .halted       (halted),
    .instr_retired(instr_retired)
  );

  always #5 clk = ~clk;   // 100 MHz sim clock (period irrelevant)

  // ------------------------------------------------------------ bookkeeping
  int fails  = 0;
  int passes = 0;
  int n_retired = 0, n_loads = 0, n_stores = 0, cycles = 0;
  logic monitor_on = 1'b0;

  // ------------------------------------------------------------ memories
  localparam int IMEM_WORDS = 1024;
  localparam int DMEM_WORDS = 1024;

  logic [15:0] imem [0:IMEM_WORDS-1];
  logic [15:0] dmem [0:DMEM_WORDS-1];
  logic [31:0] expected [0:255];
  logic [15:0] meta [0:11];

  // IMEM: combinational read; out-of-range fetch returns HALT
  assign imem_data = (imem_addr < IMEM_WORDS) ? imem[imem_addr[9:0]] : 16'hF000;

  // DMEM: combinational read, synchronous write (outside 1K -> reads 0)
  assign dmem_rdata = (dmem_addr < DMEM_WORDS) ? dmem[dmem_addr[9:0]] : 16'h0000;

  always @(posedge clk) begin
    if (dmem_we) begin
      if (dmem_addr < DMEM_WORDS) dmem[dmem_addr[9:0]] <= dmem_wdata;
      else begin
        $display("FAIL: STORE to out-of-range address 0x%04h", dmem_addr);
        fails++;
      end
    end
  end


  task automatic check(input string what, input logic [15:0] got, input logic [15:0] exp);
    if (got === exp) begin
      $display("PASS: %-50s got 0x%04h", what, got);
      passes++;
    end else begin
      $display("FAIL: %-50s got 0x%04h expected 0x%04h", what, got, exp);
      fails++;
    end
  endtask

  // Per-cycle protocol checks.  Sampled AT the rising edge: the always block
  // sees the pre-edge values because the DUT updates with non-blocking
  // assignments, and the TB changes rst only on falling edges.
  logic [3:0] cur_op;
  assign cur_op = imem_data[15:12];

  always @(posedge clk) begin
    if (monitor_on) begin
      cycles++;
      if (instr_retired) n_retired++;
      if (dmem_re)       n_loads++;
      if (dmem_we)       n_stores++;
      // dmem_re only for an executing LOAD, dmem_we only for an executing STORE
      if (dmem_re !== (!rst && !halted && cur_op == 4'b0010)) begin
        $display("FAIL: dmem_re=%b at PC=0x%04h op=%h", dmem_re, imem_addr, cur_op); fails++;
      end
      if (dmem_we !== (!rst && !halted && cur_op == 4'b0011)) begin
        $display("FAIL: dmem_we=%b at PC=0x%04h op=%h", dmem_we, imem_addr, cur_op); fails++;
      end
      if (instr_retired !== (!rst && !halted)) begin
        $display("FAIL: instr_retired=%b (rst=%b halted=%b)", instr_retired, rst, halted); fails++;
      end
    end
  end

  // ------------------------------------------------------------ main
  int i;
  logic [15:0] halt_pc;

  initial begin
    for (i = 0; i < IMEM_WORDS; i++) imem[i] = 16'hF000;  // unfilled = HALT
    for (i = 0; i < DMEM_WORDS; i++) dmem[i] = 16'h0000;
    for (i = 0; i < 256; i++) expected[i] = 32'hFFFF_FFFF;
    $readmemh("core_meta.hex", meta, 0, 11);
    $readmemh("core_test.hex", imem, 0, meta[11] - 1);
    $readmemh("core_expected.hex", expected);

    // ---- reset: outputs must be quiet ----
    repeat (3) @(posedge clk);
    #1;
    check("reset: instr_retired = 0", {15'd0, instr_retired}, 16'd0);
    check("reset: dmem_we = 0",       {15'd0, dmem_we},       16'd0);
    check("reset: dmem_re = 0",       {15'd0, dmem_re},       16'd0);
    check("reset: halted = 0",        {15'd0, halted},        16'd0);
    check("reset: PC = 0",            imem_addr,              16'h0000);

    // ---- run ----
    @(negedge clk);
    rst = 1'b0;
    monitor_on = 1'b1;
    fork : run
      begin wait (halted === 1'b1); disable run; end
      begin repeat (20000) @(posedge clk);
            $display("FAIL: timeout, core never halted (PC=0x%04h)", imem_addr);
            fails++; disable run; end
    join

    // let a few cycles pass while halted: nothing may change
    halt_pc = imem_addr;
    repeat (5) @(posedge clk);
    @(negedge clk);
    monitor_on = 1'b0;

    $display("---- halt behaviour ----");
    check("halted stays 1",                  {15'd0, halted},        16'd1);
    check("PC frozen on HALT instruction",   imem_addr,              meta[3]);
    check("PC did not move while halted",    imem_addr,              halt_pc);
    check("instr_retired = 0 while halted",  {15'd0, instr_retired}, 16'd0);

    $display("---- counters ----");
    check("instructions retired (incl. HALT)", n_retired[15:0], meta[0]);
    check("cycles with dmem_re (LOADs)",       n_loads[15:0],   meta[1]);
    check("cycles with dmem_we (STOREs)",      n_stores[15:0],  meta[2]);

    $display("---- DMEM results ----");
    for (i = 0; i < 256 && expected[i] !== 32'hFFFF_FFFF; i++)
      check($sformatf("DMEM[0x%04h]", expected[i][31:16]),
            dmem[expected[i][25:16]], expected[i][15:0]);

    $display("---- final registers ----");
    for (i = 1; i < 8; i++)
      check($sformatf("r%0d", i), dut.u_rf.regs[i], meta[3+i]);

    // ---- re-assert reset: core must leave HALT and restart at PC 0 ----
    $display("---- reset from halted ----");
    rst = 1'b1;
    @(posedge clk); #1;
    check("after reset: halted = 0", {15'd0, halted}, 16'd0);
    check("after reset: PC = 0",     imem_addr,       16'h0000);
    rst = 1'b0;
    @(posedge clk); #1;
    check("after reset: PC advances (JMP main)", imem_addr, 16'h0003);

    $display("============================================");
    if (fails == 0) $display("ALL TESTS PASSED (%0d checks, %0d cycles)", passes, cycles);
    else            $display("%0d TEST(S) FAILED (%0d passed)", fails, passes);
    $display("============================================");
    $finish;
  end

endmodule

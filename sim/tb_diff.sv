// tb_diff.sv - run one program on cpu_core, dump DMEM[0..63] + cycle count.
`timescale 1ns/1ps
module tb_diff;
  parameter PROG = "diff/prog.hex";
  parameter OUT  = "diff/rtl.txt";
  logic clk = 0, rst = 1;
  always #5 clk = ~clk;
  logic [15:0] imem [0:1023];
  logic [15:0] dmem [0:1023];
  logic [15:0] ia, id, da, dw, dr;
  logic we, re, halted, ret;
  initial begin
    for (int i = 0; i < 1024; i++) dmem[i] = 16'h0;
    $readmemh(PROG, imem);
  end
  assign id = imem[ia[9:0]];
  assign dr = dmem[da[9:0]];
  always @(posedge clk) if (we) dmem[da[9:0]] <= dw;
  cpu_core dut(.clk, .rst, .imem_addr(ia), .imem_data(id), .dmem_addr(da), .dmem_wdata(dw),
               .dmem_we(we), .dmem_re(re), .dmem_rdata(dr), .halted, .instr_retired(ret));
  int cyc = 0, fd;
  initial begin
    repeat (2) @(posedge clk); rst = 0;
    while (!halted && cyc < 20000) begin @(posedge clk); cyc++; end
    fd = $fopen(OUT, "w");
    for (int i = 0; i < 64; i++) $fwrite(fd, "%04x\n", dmem[i]);
    $fwrite(fd, "halted=%0d\n", halted);
    $fclose(fd); $finish;
  end
endmodule

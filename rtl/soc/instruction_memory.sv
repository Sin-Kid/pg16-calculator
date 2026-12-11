// instruction_memory.sv
// 1K x 16 instruction ROM, combinational (asynchronous) read.
// Contents are loaded from a hex file produced by sw/asm.py.
// On the GW1NR-9 this synthesizes to LUT-based ROM.
module instruction_memory #(
  parameter        PROG  = "prog.hex",
  parameter int    DEPTH = 1024
) (
  input  logic [15:0] addr,
  output logic [15:0] data
);
  logic [15:0] rom [0:DEPTH-1];

  // NOTE: no zero-fill loop here - Yosys drops $readmemh contents when the
  // array is also initialised by a loop. sw/asm.py pads the hex to DEPTH words.
  initial $readmemh(PROG, rom);

  assign data = rom[addr[$clog2(DEPTH)-1:0]];
endmodule

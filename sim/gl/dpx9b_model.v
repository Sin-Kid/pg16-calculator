// DPX9B behavioural model (Gowin GW1N dual-port BSRAM, 18-bit mode) for gate-level sim.
// Yosys ships only a black-box stub for this cell. Modelled per Gowin UG285:
// AD[13:4] = word address in x18 mode, AD[1:0] = byte write enables,
// READ_MODE 0 = bypass (output register loads on the clock edge),
// WRITE_MODE 0 = normal (output holds), 1 = write-through, 2 = read-before-write.
// INIT values are ignored (both instances in this design start all-zero).
module DPX9B #(
  parameter READ_MODE0 = 1'b0, READ_MODE1 = 1'b0,
  parameter WRITE_MODE0 = 2'b00, WRITE_MODE1 = 2'b00,
  parameter BIT_WIDTH_0 = 18, BIT_WIDTH_1 = 18,
  parameter BLK_SEL_0 = 3'b000, BLK_SEL_1 = 3'b000,
  parameter RESET_MODE = "SYNC",
  parameter [287:0] INIT_RAM_00 = 288'h0,
  parameter [287:0] INIT_RAM_01 = 288'h0,
  parameter [287:0] INIT_RAM_02 = 288'h0,
  parameter [287:0] INIT_RAM_03 = 288'h0,
  parameter [287:0] INIT_RAM_04 = 288'h0,
  parameter [287:0] INIT_RAM_05 = 288'h0,
  parameter [287:0] INIT_RAM_06 = 288'h0,
  parameter [287:0] INIT_RAM_07 = 288'h0,
  parameter [287:0] INIT_RAM_08 = 288'h0,
  parameter [287:0] INIT_RAM_09 = 288'h0,
  parameter [287:0] INIT_RAM_0A = 288'h0,
  parameter [287:0] INIT_RAM_0B = 288'h0,
  parameter [287:0] INIT_RAM_0C = 288'h0,
  parameter [287:0] INIT_RAM_0D = 288'h0,
  parameter [287:0] INIT_RAM_0E = 288'h0,
  parameter [287:0] INIT_RAM_0F = 288'h0,
  parameter [287:0] INIT_RAM_10 = 288'h0,
  parameter [287:0] INIT_RAM_11 = 288'h0,
  parameter [287:0] INIT_RAM_12 = 288'h0,
  parameter [287:0] INIT_RAM_13 = 288'h0,
  parameter [287:0] INIT_RAM_14 = 288'h0,
  parameter [287:0] INIT_RAM_15 = 288'h0,
  parameter [287:0] INIT_RAM_16 = 288'h0,
  parameter [287:0] INIT_RAM_17 = 288'h0,
  parameter [287:0] INIT_RAM_18 = 288'h0,
  parameter [287:0] INIT_RAM_19 = 288'h0,
  parameter [287:0] INIT_RAM_1A = 288'h0,
  parameter [287:0] INIT_RAM_1B = 288'h0,
  parameter [287:0] INIT_RAM_1C = 288'h0,
  parameter [287:0] INIT_RAM_1D = 288'h0,
  parameter [287:0] INIT_RAM_1E = 288'h0,
  parameter [287:0] INIT_RAM_1F = 288'h0,
  parameter [287:0] INIT_RAM_20 = 288'h0,
  parameter [287:0] INIT_RAM_21 = 288'h0,
  parameter [287:0] INIT_RAM_22 = 288'h0,
  parameter [287:0] INIT_RAM_23 = 288'h0,
  parameter [287:0] INIT_RAM_24 = 288'h0,
  parameter [287:0] INIT_RAM_25 = 288'h0,
  parameter [287:0] INIT_RAM_26 = 288'h0,
  parameter [287:0] INIT_RAM_27 = 288'h0,
  parameter [287:0] INIT_RAM_28 = 288'h0,
  parameter [287:0] INIT_RAM_29 = 288'h0,
  parameter [287:0] INIT_RAM_2A = 288'h0,
  parameter [287:0] INIT_RAM_2B = 288'h0,
  parameter [287:0] INIT_RAM_2C = 288'h0,
  parameter [287:0] INIT_RAM_2D = 288'h0,
  parameter [287:0] INIT_RAM_2E = 288'h0,
  parameter [287:0] INIT_RAM_2F = 288'h0,
  parameter [287:0] INIT_RAM_30 = 288'h0,
  parameter [287:0] INIT_RAM_31 = 288'h0,
  parameter [287:0] INIT_RAM_32 = 288'h0,
  parameter [287:0] INIT_RAM_33 = 288'h0,
  parameter [287:0] INIT_RAM_34 = 288'h0,
  parameter [287:0] INIT_RAM_35 = 288'h0,
  parameter [287:0] INIT_RAM_36 = 288'h0,
  parameter [287:0] INIT_RAM_37 = 288'h0,
  parameter [287:0] INIT_RAM_38 = 288'h0,
  parameter [287:0] INIT_RAM_39 = 288'h0,
  parameter [287:0] INIT_RAM_3A = 288'h0,
  parameter [287:0] INIT_RAM_3B = 288'h0,
  parameter [287:0] INIT_RAM_3C = 288'h0,
  parameter [287:0] INIT_RAM_3D = 288'h0,
  parameter [287:0] INIT_RAM_3E = 288'h0,
  parameter [287:0] INIT_RAM_3F = 288'h0,
  parameter [287:0] INIT_RAMP_00 = 288'h0
) (
  output reg [17:0] DOA, DOB,
  input [17:0] DIA, DIB,
  input [13:0] ADA, ADB,
  input [2:0] BLKSELA, BLKSELB,
  input CLKA, CLKB, CEA, CEB, OCEA, OCEB, RESETA, RESETB, WREA, WREB
);
  reg [17:0] mem [0:1023];
  integer i;
  initial begin for (i = 0; i < 1024; i = i + 1) mem[i] = 18'h0; DOA = 0; DOB = 0; end
  wire [9:0] aa = ADA[13:4], ab = ADB[13:4];
  wire [17:0] newa = {ADA[1] ? DIA[17:9] : mem[aa][17:9], ADA[0] ? DIA[8:0] : mem[aa][8:0]};
  wire [17:0] newb = {ADB[1] ? DIB[17:9] : mem[ab][17:9], ADB[0] ? DIB[8:0] : mem[ab][8:0]};
  always @(posedge CLKA) if (CEA) begin
    if (WREA) begin
      if (WRITE_MODE0 == 1) DOA <= newa; else if (WRITE_MODE0 == 2) DOA <= mem[aa];
      mem[aa] <= newa;
    end else DOA <= mem[aa];
  end
  always @(posedge CLKB) if (CEB) begin
    if (WREB) begin
      if (WRITE_MODE1 == 1) DOB <= newb; else if (WRITE_MODE1 == 2) DOB <= mem[ab];
      mem[ab] <= newb;
    end else DOB <= mem[ab];
  end
endmodule

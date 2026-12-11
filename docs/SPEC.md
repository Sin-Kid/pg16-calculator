# PG-16 Calculator — Shared Specification (v1.0)

This file is the single source of truth. Every RTL module, the assembler,
the Python reference simulator and the PCB pin map must match it exactly.

## 1. Target

- FPGA module: Sipeed Tang Nano 9K (Gowin GW1NR-LV9QN88PC6/I5), 27 MHz on-board crystal.
- CPU clock: 27 MHz (no PLL in v1).
- Display: 1.8" ST7735 TFT, 128x160, SPI (write-only).
- Input: 4x4 matrix keypad (tactile switches on the PCB).
- Debug: UART TX 115200 8N1 via the Tang Nano's on-board USB-UART (BL702) pin.
- HDL: synthesizable SystemVerilog subset that works with **Icarus Verilog `-g2012`**
  and **Yosys `read_verilog -sv`**: use `logic`, `always_ff`, `always_comb`,
  `typedef enum`, `localparam`. Do NOT use interfaces, classes, packages,
  `unique case`, structs in ports, or SVA in RTL files.
- Reset: active-high synchronous `rst` inside the design.

## 2. Programmer's model

- 16-bit data, 16-bit instructions, word-addressed memories (address = word index).
- 8 registers r0–r7, 16-bit. **r0 is hard-wired to 0** (writes ignored).
- r7 is the link register for JAL (convention; JALR can use any rd).
- PC is 16 bits, counts instructions (PC+1 = next instruction).
- Harvard: separate instruction memory (IMEM) and data/IO space.

## 3. Instruction formats (bit 15 = MSB)

```
R-type:  [15:12]=0000 [11:9]=rd [8:6]=rs1 [5:3]=rs2 [2:0]=funct
I-type:  [15:12]=op   [11:9]=rd [8:6]=rs1 [5:0]=imm6 (signed, -32..31)
M-type:  [15:12]=op   [11:9]=rd [8:0]=imm9 (MOVI: signed -256..255; LUI/LLI use imm9[7:0])
J-type:  [15:12]=op   [11:0]=imm12 (signed offset, -2048..2047)
```

## 4. Instruction set

| op   | Mnemonic                | Format | Operation |
|------|-------------------------|--------|-----------|
| 0000 | ADD rd, rs1, rs2        | R f=000 | rd = rs1 + rs2 |
| 0000 | SUB rd, rs1, rs2        | R f=001 | rd = rs1 - rs2 |
| 0000 | AND rd, rs1, rs2        | R f=010 | rd = rs1 & rs2 |
| 0000 | OR  rd, rs1, rs2        | R f=011 | rd = rs1 \| rs2 |
| 0000 | XOR rd, rs1, rs2        | R f=100 | rd = rs1 ^ rs2 |
| 0000 | SLL rd, rs1, rs2        | R f=101 | rd = rs1 << rs2[3:0] |
| 0000 | SRL rd, rs1, rs2        | R f=110 | rd = rs1 >> rs2[3:0] (logical) |
| 0000 | SLT rd, rs1, rs2        | R f=111 | rd = ($signed(rs1) < $signed(rs2)) ? 1 : 0 |
| 0001 | ADDI rd, rs1, imm6      | I | rd = rs1 + sext(imm6) |
| 0010 | LOAD rd, imm6(rs1)      | I | rd = MEM[rs1 + sext(imm6)] |
| 0011 | STORE rd, imm6(rs1)     | I | MEM[rs1 + sext(imm6)] = rd  (rd field is the SOURCE) |
| 0100 | BEQ rd, rs1, label      | I | if (rd == rs1) PC = PC + 1 + sext(imm6) |
| 0101 | BNE rd, rs1, label      | I | if (rd != rs1) PC = PC + 1 + sext(imm6) |
| 0110 | JALR rd, rs1, imm6      | I | t = PC + 1; PC = rs1 + sext(imm6); rd = t |
| 0111 | MOVI rd, imm9           | M | rd = sext(imm9) |
| 1000 | LUI rd, imm8            | M | rd = {imm9[7:0], 8'h00} |
| 1001 | LLI rd, imm8            | M | rd = {rd[15:8], imm9[7:0]} |
| 1010 | JMP label               | J | PC = PC + 1 + sext(imm12) |
| 1011 | JAL label               | J | r7 = PC + 1; PC = PC + 1 + sext(imm12) |
| 1100–1110 | reserved           | — | treat as NOP (future MUL/DIV) |
| 1111 | HALT                    | — | stop: PC stops advancing, `halted` output = 1 |

- NOP = `ADD r0, r0, r0` = 0x0000.
- Branch/jump offsets are relative to PC+1 (the next instruction).
- Assembler pseudo-instructions: `NOP`, `LI rd, imm16` (→ MOVI if it fits in -256..255,
  else LUI+LLI), `MOV rd, rs` (→ ADD rd, rs, r0), `RET` (→ JALR r0, r7, 0),
  `CALL label` (→ JAL label), `INC rd` (→ ADDI rd, rd, 1), `DEC rd` (→ ADDI rd, rd, -1).

## 5. Memory map (data/IO space, 16-bit word addresses)

| Address        | Name         | R/W | Description |
|----------------|--------------|-----|-------------|
| 0x0000–0x03FF  | DMEM         | R/W | 1K x 16 data RAM |
| 0xF000–0xF13F  | TEXTBUF      | W (R optional) | 16 cols x 20 rows text buffer, addr = 0xF000 + row*16 + col. Word = {4'b0, color[3:0], ascii[7:0]} |
| 0xFF00         | KEY_STATUS   | R   | bit0 = 1 when a key press is waiting |
| 0xFF01         | KEY_DATA     | R   | bits[3:0] = key code; reading clears KEY_STATUS.bit0 |
| 0xFF02         | LEDS         | W   | bits[5:0] drive the Tang Nano's 6 on-board LEDs (1 = on; top level inverts, LEDs are active-low) |
| 0xFF03         | CYCLE_LO     | R   | free-running 32-bit cycle counter, low 16 bits (latches high half into CYCLE_HI shadow on read) |
| 0xFF04         | CYCLE_HI     | R   | high 16 bits (value latched when CYCLE_LO was read) |
| 0xFF05         | UART_TX      | W   | write bits[7:0] to transmit one byte |
| 0xFF06         | UART_STATUS  | R   | bit0 = 1 while transmitter busy |
| other          | —            | —   | reads return 0, writes ignored |

Reads are combinational in the single-cycle core view: the SoC returns `rdata` in the same
cycle for DMEM (implemented as async-read distributed RAM in v1) and MMIO.

## 6. Text buffer colours (4-bit palette index → RGB565)

| idx | colour  | RGB565 |
|-----|---------|--------|
| 0 | white   | 0xFFFF |
| 1 | yellow  | 0xFFE0 |
| 2 | cyan    | 0x07FF |
| 3 | green   | 0x07E0 |
| 4 | red     | 0xF800 |
| 5 | orange  | 0xFD20 |
| 6 | grey    | 0x8410 |
| 7 | black-on-white (inverse) | fg 0x0000, bg 0xFFFF |
| 8–15 | same as 0–7 | — |

Background is black (0x0000) except index 7. Font: 8x8, ASCII 0x20–0x7F, classic IBM-style.
Characters outside 0x20–0x7F render as blank.

## 7. Keypad

Matrix 4 rows (driven, active-low one at a time) x 4 columns (inputs with pull-ups, active-low).

```
          col0  col1  col2  col3
row0:      7     8     9     ÷
row1:      4     5     6     ×
row2:      1     2     3     −
row3:      C     0     =     +
```

Key codes: digits 0–9 → 0x0–0x9, `+`=0xA, `−`=0xB, `×`=0xC, `÷`=0xD, `=`=0xE, `C`=0xF.
Scanner: ~1 kHz row scan, 20 ms debounce, one event per press (no auto-repeat).

## 8. SoC block diagram

```
 keypad ─► keypad_scanner ─► mmio ◄──┐
 TFT ◄─ st7735_text_ctrl ◄─ textbuf ◄─┤
 UART ◄─ uart_tx ◄────────── mmio ◄──┤
 LEDs ◄──────────────────── mmio ◄──┤
                                     │ data bus (addr, wdata, we, re, rdata)
 imem (ROM, $readmemh "prog.hex") ─► cpu_core
                                     │
 dmem (1K x 16) ◄────────────────────┘
```

## 9. Module interfaces (fixed so agents can work in parallel)

```systemverilog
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

module keypad_scanner #(parameter CLK_HZ = 27_000_000) (
  input  logic clk, rst,
  output logic [3:0] rows_n,   // to keypad rows, active-low
  input  logic [3:0] cols_n,   // from keypad columns, active-low, pulled up
  output logic       key_valid,// 1-cycle pulse per debounced press
  output logic [3:0] key_code
);

module uart_tx #(parameter CLK_HZ = 27_000_000, BAUD = 115_200) (
  input  logic clk, rst,
  input  logic [7:0] data, input logic start,
  output logic tx, busy
);

module st7735_text_ctrl #(parameter CLK_HZ = 27_000_000) (
  input  logic clk, rst,
  // text buffer write port (from mmio)
  input  logic        tb_we,
  input  logic [8:0]  tb_addr,    // 0..319
  input  logic [11:0] tb_wdata,   // {color[3:0], ascii[7:0]}
  // ST7735 pins
  output logic lcd_sck, lcd_mosi, lcd_cs_n, lcd_dc, lcd_rst_n, lcd_bl
);
// Continuously refreshes the whole 128x160 screen from the text buffer.

module soc_top #(parameter PROG = "prog.hex") (
  input  logic clk, rst,
  output logic [3:0] kp_rows_n, input logic [3:0] kp_cols_n,
  output logic lcd_sck, lcd_mosi, lcd_cs_n, lcd_dc, lcd_rst_n, lcd_bl,
  output logic uart_tx_o,
  output logic [5:0] leds,         // active-high here
  output logic halted
);
```

## 10. Repository layout

```
pg16-calculator/
  docs/SPEC.md            this file
  rtl/core/               alu.sv register_file.sv program_counter.sv instruction_decoder.sv
                          control_unit.sv branch_unit.sv cpu_core.sv
  rtl/periph/             keypad_scanner.sv uart_tx.sv spi_master.sv st7735_text_ctrl.sv font_rom.sv
  rtl/soc/                instruction_memory.sv data_memory.sv mmio.sv soc_top.sv
  rtl/board/              tangnano9k_top.sv
  sim/                    testbenches (tb_*.sv) + Makefile
  sw/                     assembler (asm.py), reference simulator (iss.py), programs (*.s)
  fpga/                   tangnano9k.cst, build scripts
  pcb/                    PCB design package
```

<div align="center">

![PG-16](docs/images/banner.png)

# PG-16 — a 16-bit RISC CPU, from ISA to PCB

**A processor designed from scratch in SystemVerilog, running a handheld calculator on a Tang Nano 9K FPGA, on a custom PCB.**

![HDL](https://img.shields.io/badge/HDL-SystemVerilog-1f6feb)
![FPGA](https://img.shields.io/badge/FPGA-Gowin%20GW1NR--9-orange)
![Toolchain](https://img.shields.io/badge/toolchain-Yosys%20%7C%20nextpnr%20%7C%20Apicula-2ea44f)
![PCB](https://img.shields.io/badge/PCB-KiCad-314cb0)
![Tests](https://img.shields.io/badge/tests-passing-brightgreen)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

</div>

---

## What is this?

PG-16 is my final-year VLSI project. I designed every layer of a small computer myself:

| Layer | What I built |
|---|---|
| **Instruction set** | 16-bit RISC ISA: 8 registers, R/I/M/J formats, 19 instructions + pseudo-ops |
| **Processor** | Single-cycle CPU in SystemVerilog: ALU, register file, decoder, control, branch unit |
| **System-on-chip** | Memory-mapped I/O, keypad scanner, UART, SPI display controller with a text-mode renderer |
| **Software** | Two-pass assembler, instruction-set simulator, calculator firmware with software multiply/divide |
| **FPGA** | Open-source flow (Yosys → nextpnr → gowin_pack) for the Sipeed Tang Nano 9K |
| **Hardware** | 2-layer 90 × 150 mm handheld PCB in KiCad: 4×4 keypad, 1.8" TFT, battery option |

<div align="center">
<img src="docs/images/sim_screens.png" width="100%" alt="Calculator screens captured from full-system RTL simulation">
<br><sub>Screens rendered by the real ST7735 driver in full-system simulation: the CPU runs the firmware, the testbench captures the SPI pixel stream.</sub>
</div>

---

## Architecture

```mermaid
flowchart LR
    subgraph SoC["PG-16 SoC (Tang Nano 9K, 27 MHz)"]
        IMEM["Instruction ROM<br/>1K × 16"] --> CPU
        CPU["PG-16 CPU<br/>single-cycle"] <--> BUS{{"Address decoder<br/>(mmio)"}}
        BUS <--> DMEM["Data RAM<br/>1K × 16"]
        BUS --> TB["Text buffer<br/>16 × 20 chars"]
        BUS <--> KEY["Keypad scanner<br/>debounce"]
        BUS --> UART["UART TX<br/>115200 8N1"]
        BUS --> LED["LEDs"]
        TB --> LCD["ST7735 controller<br/>font ROM + SPI"]
    end
    KP["4×4 keypad"] --> KEY
    LCD --> TFT["1.8 inch TFT<br/>128×160"]
    UART --> PC["USB serial"]
```

### Instruction set

Every instruction is 16 bits. `r0` is hard-wired to zero; `r7` is the link register.

```
R-type  | 0000 | rd  | rs1 | rs2 | funct |   ADD SUB AND OR XOR SLL SRL SLT
I-type  |  op  | rd  | rs1 |   imm6      |   ADDI LOAD STORE BEQ BNE JALR
M-type  |  op  | rd  |      imm9         |   MOVI LUI LLI
J-type  |  op  |         imm12           |   JMP JAL
        15  12 11  9 8   6 5   3 2    0     + HALT, NOP
```

Pseudo-instructions: `LI` (any 16-bit constant), `MOV`, `CALL`, `RET`, `INC`, `DEC`, `NOP`.
The full specification is in [`docs/SPEC.md`](docs/SPEC.md).

### Memory map

| Address | Device | Access |
|---|---|---|
| `0x0000–0x03FF` | Data RAM (stack grows down from `0x03FF`) | R/W |
| `0xF000–0xF13F` | Text buffer: 16 × 20 characters, 16 colours | W |
| `0xFF00` / `0xFF01` | Keypad status / key code | R |
| `0xFF02` | LEDs | W |
| `0xFF03` / `0xFF04` | 32-bit cycle counter | R |
| `0xFF05` / `0xFF06` | UART data / busy | W / R |

---

## The calculator

<img align="right" src="docs/images/pg16_screen.png" width="240" alt="Calculator screen">

- Unsigned 4-digit entry, signed 16-bit results (−32768 … 32767)
- `+ − × ÷` with left-to-right chaining (`2+3×4 = 20`) and result reuse after `=`
- **Multiply and divide in software** (shift-and-add, long division): the ISA has no MUL/DIV
- Overflow and divide-by-zero show **ERR** in red
- History of the last 4 calculations
- **CYC:** the CPU cycle count for each calculation, measured with the hardware counter
- Every result is also sent over UART: `125*17=2125`

```
 7  8  9  ÷
 4  5  6  ×
 1  2  3  −
 C  0  =  +
```
<br clear="right"/>

---

## Verification

| Test | What it proves | Result |
|---|---|---|
| `make core` | Every instruction, edge cases, r0, HALT, reset (self-checking) | 74/74 checks |
| `make alu` | ALU against a behavioural model | 161,056 vectors |
| `make diff` | **Random differential test**: 300 random programs, RTL vs. Python ISS | 0 mismatches |
| `make periph` | UART, keypad (with contact bounce), font, SPI, ST7735 pixel-exact frames | 5/5 benches |
| `make soc` | Whole system: keypad → CPU → firmware → TFT + UART | `125*17=2125` |
| `make gl` | **Gate-level simulation** of the synthesized FPGA netlist | `125*17=2125` |
| `sw/` unit tests | Assembler encodings, ISS, calculator behaviour (52 tests) | pass |
| `sw/fuzz_calc.py` | 500 random key sequences vs. an independent model | 0 mismatches |

<details>
<summary>Gate-level simulation notes</summary>

The Yosys 0.71 Gowin simulation library ships the block RAM cells `SPX9` / `DPX9B` as empty
black boxes, and its `IOBUF` model contains `assign I = IO;` (it should be `assign O = IO;`).
[`sim/gl/`](sim/gl) contains behavioural BRAM models and a script that patches the library,
so the real post-synthesis netlist can be simulated.
</details>

---

## FPGA results

Tang Nano 9K (GW1NR-LV9QN88PC6/I5), open-source flow:

| Resource | Used | Available | |
|---|---:|---:|---:|
| LUT4 | 2,737 | 8,640 | 31 % |
| Flip-flops | 441 | 6,480 | 6 % |
| Block RAM | 4 | 26 | 15 % |
| **Fmax** | **27.66 MHz** | target 27 MHz | ✅ |

A prebuilt bitstream is in [`fpga/prebuilt/pg16_calc.fs`](fpga/prebuilt).

---

## PCB

<div align="center">
<img src="docs/images/pcb_routed.png" width="38%" alt="Routed PCB">
&nbsp;&nbsp;
<img src="docs/images/pcb_front_back.png" width="56%" alt="Front copper and back copper">
</div>

- 90 × 150 mm, 2 layers, GND pour on both sides; 0.3 mm signal, 0.8 mm power tracks
- Tang Nano 9K on sockets, 1.8" ST7735 TFT header, 16 × 12 mm keys with diodes
- Optional LiPo: TP4056 charger → MT3608 boost → 5 V
- KiCad DRC: **0 errors, 0 unconnected**
- Generated from the netlist with KiCad's Python API ([`pcb/kicad/build_board.py`](pcb/kicad/build_board.py)),
  autorouted with Freerouting
- Gerbers ready for fabrication: [`pcb/gerbers/pg16_calc_gerbers.zip`](pcb/gerbers)

Schematic, layout guide and bill of materials with Indian prices: [`pcb/`](pcb).

---

## Quick start

```bash
# tools (Ubuntu/WSL)
sudo apt install iverilog
pip install yowasp-yosys yowasp-nextpnr-himbaechel-gowin apycula

# software tests and a calculator run in the instruction-set simulator
cd sw && python3 -m unittest test_asm test_iss test_calc
python3 iss.py calc.hex --keys "125*17="

# hardware simulations
cd ../sim && make core alu diff periph soc

# FPGA bitstream, then load it onto the board
cd .. && ./fpga/build.sh
openFPGALoader -b tangnano9k fpga/build/pg16_calc.fs
```

Write your own program:

```asm
; Fibonacci numbers into DMEM 0x100..
        LI   r1, 0          ; F(n-2)
        LI   r2, 1          ; F(n-1)
        LI   r3, 0x100      ; pointer
        MOVI r4, 25         ; count
loop:   STORE r1, 0(r3)
        ADD  r5, r1, r2
        MOV  r1, r2
        MOV  r2, r5
        INC  r3
        DEC  r4
        BNE  r4, r0, loop
        HALT
```
```bash
python3 sw/asm.py my.s -o my.hex -l my.lst && python3 sw/iss.py my.hex --dump-mem 0x100:25 --no-screen
```

---

## Repository layout

```
docs/          SPEC.md (ISA, encodings, memory map, interfaces), images
rtl/core/      alu, register_file, program_counter, instruction_decoder, control_unit, branch_unit, cpu_core
rtl/soc/       instruction_memory, data_memory, mmio, soc_top
rtl/periph/    keypad_scanner, uart_tx, spi_master, st7735_text_ctrl, font_rom (+ gen_font.py)
rtl/board/     tangnano9k_top (reset, open-drain keypad rows)
sim/           self-checking testbenches, random differential test, gate-level test
sw/            asm.py, iss.py, calc.s (firmware), tests, example programs
fpga/          pin constraints, pin map, build script, prebuilt bitstream
pcb/           KiCad project + scripts, Gerbers, schematic, layout guide, BOM
sticker/       "PG-16 by Pavan-G" chip-marking stickers (print-ready PDF)
```

---

## Roadmap

- [x] ISA, single-cycle CPU, SoC, firmware
- [x] Full verification: unit, random differential, fuzz, gate-level
- [x] FPGA bitstream, PCB with Gerbers
- [ ] Bring-up on real hardware
- [ ] 5-stage pipeline with hazard detection and forwarding; single-cycle vs. pipelined CPI comparison
- [ ] ASIC flow with LibreLane: GDSII layout, timing, area and power reports
- [ ] Tiny Tapeout submission of a reduced core

## Known limitations

- Timing margin at 27 MHz is about 2 %; the data RAM is read on the falling clock edge. A 13.5 MHz
  clock enable is the planned fallback.
- Check the Tang Nano header orientation against the board silkscreen before ordering PCBs.
- No KiCad schematic sheet yet: the board was built from the SKiDL netlist ([`pcb/calc_skidl.py`](pcb/calc_skidl.py)).

---

<div align="center">

**Designed by Pavan-G** · MIT License · <sub>PG-16 is unrelated to Bruce Jacob's RiSC-16 teaching ISA.</sub>

</div>

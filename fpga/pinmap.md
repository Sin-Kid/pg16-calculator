# Tang Nano 9K pin map: PG-16 calculator

This file must agree with `fpga/tangnano9k.cst`, `rtl/board/tangnano9k_top.sv`
(port names), `pcb/schematic.md` and `pcb/calc.net`.

## 1. How the module headers are numbered on this PCB

Hold the Tang Nano 9K component side up with the **USB-C connector at the top**.
- **J1** is the **left** 1x24 header (S2 button side). J1 pin 1 is at the top, next to USB-C.
- **J2** is the **right** 1x24 header (S1 button side). J2 pin 1 is at the top, next to USB-C.

Pin 1 of both headers has a square pad on the module (you can see it in the Sipeed pinmap image).
Pitch is 2.54 mm. The two rows are **22.86 mm (0.900") apart, centre to centre**. That figure is
*est.*: I measured it from the Sipeed pinmap render (≈9.07 pitches), and it fits the 26 mm module
width in the datasheet. **Check it with calipers on your own module before ordering the PCB.**

### Full header table (FPGA pin numbers)

| Pos | J1 (left) FPGA pin | J1 notes (on-board use) | J2 (right) FPGA pin | J2 notes (on-board use) |
|----:|---|---|---|---|
| 1 | 38 | TF_CS, bank 2 | 63 | RGB_INIT, bank 1 |
| 2 | 37 | TF_MOSI, bank 2 | 86 | RGB_BL, **bank 3 1.8 V** |
| 3 | 36 | TF_SCLK, bank 2 | 85 | **1.8 V** |
| 4 | 39 | TF_MISO, bank 2 | 84 | **1.8 V** |
| 5 | **25** | free, bank 2 | 83 | **1.8 V** |
| 6 | **26** | free, bank 2 | 82 | **1.8 V** |
| 7 | **27** | free, bank 2 | 81 | **1.8 V** |
| 8 | **28** | free, bank 2 | 80 | **1.8 V** |
| 9 | **29** | free, bank 2 | 79 | **1.8 V** |
| 10 | **30** | free, bank 2 | **77** | SPILCD_MO (FPC), 3.3 V |
| 11 | **33** | RGB_DE (40-pin FPC), bank 2 | **76** | SPILCD_CK (FPC), 3.3 V |
| 12 | **34** | RGB_VS, bank 2 | 75 | RGB_R3 / HDMI_D2P |
| 13 | 40 | RGB_HS, bank 2 (expansion) | 74 | RGB_R4 / HDMI_D2N |
| 14 | 35 | RGB_CK, bank 2 (expansion) | 73 | RGB_R5 / HDMI_D1P |
| 15 | 41 | RGB_B7, bank 2 (expansion) | 72 | RGB_R6 / HDMI_D1N |
| 16 | 42 | RGB_B6, bank 2 (expansion) | 71 | RGB_R7 / HDMI_D0P |
| 17 | 51 | RGB_B5, bank 1 | 70 | RGB_G2 / HDMI_D0N |
| 18 | 53 | RGB_B4, bank 1 | **5V** | power (USB VBUS rail) |
| 19 | 54 | RGB_B3, bank 1 | **48** | SPILCD_CS (FPC), bank 1 |
| 20 | 55 | RGB_G7, bank 1 | **49** | SPILCD_RS (FPC), bank 1 |
| 21 | 56 | RGB_G6, bank 1 | **31** | RGB_INIT, bank 2 |
| 22 | 57 | RGB_G5, bank 1 | **32** | RGB_INIT, bank 2 |
| 23 | 68 | RGB_G4 / HDMI_CKN | **GND** | ground |
| 24 | 69 | RGB_G3 / HDMI_CKP | **3V3** | 3.3 V out |

Pins in **bold** are used by this design. Pins 68–75 go to the HDMI connector, which Sipeed
says is pulled up, so avoid them. Pins 79–86 are on the 1.8 V bank, so don't use them for 3.3 V
parts.

## 2. Signal assignment (the answer)

| Top-level port (`tangnano9k_top`) | Dir | FPGA pin | Bank / VCCIO | IO_TYPE | Module header pin | PCB net (after series R) | PCB destination |
|---|---|---:|---|---|---|---|---|
| `sys_clk` | in | 52 | bank 1, 3.3 V | LVCMOS33 | (on-board 27 MHz XO) | – | – |
| `btn_s1_n` (reset, active-low) | in | 4 | bank 3, **1.8 V** | LVCMOS18 | (on-board button, schematic "S2") | – | – |
| `kp_rows_n[0]` | out (OD) | 25 | bank 2, 3.3 V | LVCMOS33 | J1.5 | `KP_ROW0_N_FPGA` → R1 100R → `KP_ROW0_N` | keypad row 0 (7 8 9 ÷) |
| `kp_rows_n[1]` | out (OD) | 26 | bank 2, 3.3 V | LVCMOS33 | J1.6 | `KP_ROW1_N_FPGA` → R2 → `KP_ROW1_N` | row 1 (4 5 6 ×) |
| `kp_rows_n[2]` | out (OD) | 27 | bank 2, 3.3 V | LVCMOS33 | J1.7 | `KP_ROW2_N_FPGA` → R3 → `KP_ROW2_N` | row 2 (1 2 3 −) |
| `kp_rows_n[3]` | out (OD) | 28 | bank 2, 3.3 V | LVCMOS33 | J1.8 | `KP_ROW3_N_FPGA` → R4 → `KP_ROW3_N` | row 3 (C 0 = +) |
| `kp_cols_n[0]` | in, PU | 29 | bank 2, 3.3 V | LVCMOS33 | J1.9 | `KP_COL0_N` | column 0 (7 4 1 C) |
| `kp_cols_n[1]` | in, PU | 30 | bank 2, 3.3 V | LVCMOS33 | J1.10 | `KP_COL1_N` | column 1 (8 5 2 0) |
| `kp_cols_n[2]` | in, PU | 33 | bank 2, 3.3 V | LVCMOS33 | J1.11 | `KP_COL2_N` | column 2 (9 6 3 =) |
| `kp_cols_n[3]` | in, PU | 34 | bank 2, 3.3 V | LVCMOS33 | J1.12 | `KP_COL3_N` | column 3 (÷ × − +) |
| `lcd_mosi` | out | 77 | 3.3 V (Sipeed pinmap: bank 1) | LVCMOS33 | J2.10 | `LCD_MOSI_FPGA` → R6 33R → `LCD_MOSI` | J3.6 SDA |
| `lcd_sck` | out | 76 | 3.3 V (Sipeed pinmap: bank 1) | LVCMOS33 | J2.11 | `LCD_SCK_FPGA` → R5 33R → `LCD_SCK` | J3.7 SCK |
| `lcd_cs_n` | out | 48 | bank 1, 3.3 V | LVCMOS33 | J2.19 | `LCD_CS_N` | J3.3 CS |
| `lcd_dc` | out | 49 | bank 1, 3.3 V | LVCMOS33 | J2.20 | `LCD_DC` | J3.5 A0 |
| `lcd_rst_n` | out | 31 | bank 2, 3.3 V | LVCMOS33 | J2.21 | `LCD_RST_N` | J3.4 RESET |
| `lcd_bl` | out | 32 | bank 2, 3.3 V | LVCMOS33 | J2.22 | `LCD_BL_FPGA` → R11 47R → `LCD_BL_R` → JP1.3 | TFT LED (if JP1 = 2-3) |
| `uart_tx_o` | out | 17 | bank 2, 3.3 V | LVCMOS33 | (not on header; wired on the module to the BL702 USB-UART RX) | – | USB serial on the PC |
| `led_n[0..5]` | out | 10, 11, 13, 14, 15, 16 | bank 3, **1.8 V** | LVCMOS18 | (on-board LEDs, active-low) | – | – |
| (power) | – | – | – | – | J2.18 = 5V, J2.23 = GND, J2.24 = 3V3 | `+5V`, `GND`, `+3V3` | – |
| (expansion) | – | 40, 35, 41, 42 | bank 2, 3.3 V | – | J1.13–J1.16 | `EXP_IO40/35/41/42` | J5 |

Notes:
* The keypad's 8 pins sit next to each other (J1.5–J1.12), so they route straight down to the keypad.
  All 6 TFT pins are on J2, on the side nearest the screen.
* **Buttons.** In the Sipeed schematic, pin 3 is `PIN3_IOT2A_BUTTON_S1_1V8` and pin 4 is
  `PIN4_IOL5A_JTAG_SEL_S2_1V8`. Some third-party pages swap the S1/S2 names. The project asked for
  "pin 4" as reset and Sipeed's own examples use pin 4 as reset, so pin 4 is used here. The port is
  still named `btn_s1_n` to match the RTL.
* **OD = open-drain** (`OPEN_DRAIN=ON` in the .cst). The RTL needs no change: a '1' on `rows_n`
  becomes high-Z and the column pull-ups do the rest.
* **Unverified:** the exact VCCIO bank number of pins 76/77. The Sipeed pinmap colours them
  "bank 1 3.3 V" and the schematic labels them without `_1V8`; banks 0, 1 and 2 are all 3.3 V on
  this board. The voltage is what matters, and that is 3.3 V.

## 3. Sources
* Sipeed Tang Nano 9K wiki (pinmap image, 2x24P 2.54 mm header pads, note about HDMI pull-ups and JTAG/MODE/DONE pins):
  https://wiki.sipeed.com/hardware/en/tang/Tang-Nano-9K/Nano-9K.html. I read the pinmap image
  `clip_image010.webp` from the sipeed/sipeed_wiki GitHub repo.
* Sipeed schematics (bank voltages "BANK1 3.3V, BANK2 3.3V, BANK3 1.8V"; net names such as
  `PIN4_IOL5A_JTAG_SEL_S2_1V8`, `PIN17_IOB2A_FPGA_TX`, `PIN79..88_..._1V8`):
  https://dl.sipeed.com/fileList/TANG/Nano%209K/2_Schematic/Tang_Nano_9k_3672_Schematic.pdf and
  https://dl.sipeed.com/fileList/TANG/Nano%209K/2_Schematic/Tang_nano_9K_3674_schematics.pdf
* LiteX-boards platform (header order `J6 = 38 37 36 39 25 26 27 28 29 30 33 34 40 35 41 42 51 53 54 55 56 57 68 69`,
  `J7 = 63 86 85 84 83 82 81 80 79 77 76 75 74 73 72 71 70 - 48 49 31 32 - -`; LEDs/buttons LVCMOS18; UART 17/18 LVCMOS33):
  https://github.com/litex-hub/litex-boards/blob/master/litex_boards/platforms/sipeed_tang_nano_9k.py
* Sipeed example constraints (clk 52, reset 4, uart_tx 17, LEDs 10/11/13/14/15/16, SPI-LCD 76/77/48/49/47):
  https://github.com/sipeed/TangNano-9K-example (`led/src/9K_LED_project.cst`, `uart/src/top.cst`, `spi_lcd/src/lcd114_test.cst`)
* Tang Nano 9K datasheet v1.0 (board 70.0 x 26.0 mm, Type-C 5 V ±10 % 0.5 A): https://aws.robu.in/wp-content/uploads/2024/04/Datasheet-14.pdf
* Third-party reference (clk 52, LEDs active-low, buttons 3/4, TX 17): https://senolgulgonul.github.io/verilog/weeks/tang-nano-9k-reference.html
* Apicula (open-source Gowin flow) has fuse entries for the `OPEN_DRAIN=ON` IO attribute: https://github.com/YosysHQ/apicula

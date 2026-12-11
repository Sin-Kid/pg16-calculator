# PG-16 Calculator: carrier PCB schematic (text form)

Revision 1.0. This file matches `pcb/calc_skidl.py` → `pcb/calc.net` and `fpga/tangnano9k.cst`.
Any value marked **est.** is an estimate that I could not check against a datasheet. Confirm it on
the real part before you order the PCB.

## 1. Block diagram

```
                         USB-C (on Tang Nano)  ── programming + UART + 5 V (baseline power)
                                   │
   ┌───────────────────────────────┴──────────────────────────────┐
   │        Sipeed Tang Nano 9K  (plugs into J1 + J2 sockets)     │
   │  27 MHz XO(52)  S1/S2 btns(3,4)  6 LEDs(10-16)  BL702 UART(17)│
   │  J1 (left)                               J2 (right)          │
   │  .5-.8  rows 25..28 ─┐                  .10 MOSI 77 ─┐       │
   │  .9-.12 cols 29,30,  │                  .11 SCK  76 ─┤       │
   │         33,34 ───┐   │                  .19 CS   48 ─┤       │
   │  .13-.16 IO40,35,│   │                  .20 DC   49 ─┤       │
   │         41,42 ─┐ │   │                  .21 RST  31 ─┤       │
   │                │ │   │                  .22 BL   32 ─┤       │
   │                │ │   │      .18 5V  .23 GND  .24 3V3 │       │
   └────────────────┼─┼───┼─────────┬───────┬──────┬──────┼───────┘
                    │ │   │         │       │      │      │
          J5 expansion│  R1-R4 100R │       │      │   R5/R6 33R (SCK,MOSI)
          (3V3,GND,   │   │         │       │      │   R11 47R (BL) ─► JP1 ─┐
           4 IO)      │   ▼         │       │      │      ▼                 │
                      │ ┌──────────────┐    │      │  ┌─────────────────────┴─┐
                      └►│ 4x4 keypad   │    │      └─►│ J3  1.8" ST7735 TFT   │
                        │ SW1-SW16     │    │  JP2 ──►│ VCC GND CS RST A0 SDA │
                        │ D1-D16 opt.  │    │ (5V/3V3)│ SCK LED               │
                        │ R7-R10 PU DNP│    │         └───────────────────────┘
                        └──────────────┘    │
                                            │ +5V
   OPTIONAL BATTERY (fit for handheld use): │
   LiPo 1S ─J4─► U1 TP4056+DW01 ─OUT+─► SW17 slide ─► U2 MT3608 (5.0 V) ─► D17 1N5819 ─┘
   (charges from U1's own USB-C)   OUT- = system GND
```

## 2. Component list

| Ref | Value / part | Footprint (KiCad 8/9 library) | Notes |
|---|---|---|---|
| J1 | 1x24 female socket, 2.54 mm (Tang Nano left row) | `Connector_PinSocket_2.54mm:PinSocket_1x24_P2.54mm_Vertical` | 22.86 mm from J2, centre to centre (est., measure it) |
| J2 | 1x24 female socket, 2.54 mm (Tang Nano right row) | same | pin 18 = 5V, 23 = GND, 24 = 3V3 |
| J3 | 1x8 female socket (TFT) | `Connector_PinSocket_2.54mm:PinSocket_1x08_P2.54mm_Vertical` | order VCC GND CS RESET A0 SDA SCK LED; **check your module's silkscreen** |
| J4 | JST-PH 2-pin, 2.0 mm (battery) | `Connector_JST:JST_PH_B2B-PH-K_1x02_P2.00mm_Vertical` | optional; **check the LiPo lead polarity**, because cheap packs vary |
| J5 | 1x6 female socket (expansion) | `Connector_PinSocket_2.54mm:PinSocket_1x06_P2.54mm_Vertical` | 3V3, GND, IO40, IO35, IO41, IO42 |
| JP1 | 1x3 male header + shunt (backlight select) | `Connector_PinHeader_2.54mm:PinHeader_1x03_P2.54mm_Vertical` | 1-2: always on from 3V3 (default). 2-3: FPGA `lcd_bl` |
| JP2 | 1x3 male header + shunt (TFT VCC select) | same | 1-2: +5V (default, uses the module's 3.3 V regulator). 2-3: +3V3 |
| SW1–SW16 | 12x12 mm tactile switch + round cap (or 6x6 mm) | `Button_Switch_THT:SW_PUSH_12mm` (or `SW_PUSH_6mm`) | keypad |
| D1–D16 | 1N4148 (optional) | `Diode_THT:D_DO-35_SOD27_P7.62mm_Horizontal` | anti-ghosting; if you leave one out, **bridge its pads with a wire link** |
| R1–R4 | 100 Ω, 1/4 W | `Resistor_THT:R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal` | row series resistors |
| R5, R6 | 33 Ω | same | SCK / MOSI series termination (cuts ringing) |
| R7–R10 | 10 kΩ, **DNP** (do not populate) | same | optional stronger column pull-ups to 3V3 |
| R11 | 47 Ω | same | backlight series resistor from FPGA pin 32 |
| C1, C3 | 10 µF 16 V electrolytic | `Capacitor_THT:CP_Radial_D5.0mm_P2.00mm` | +5V and +3V3 bulk |
| C2, C4, C5 | 100 nF ceramic | `Capacitor_THT:C_Disc_D5.0mm_W2.5mm_P5.00mm` | +5V, +3V3 and TFT_VCC decoupling |
| C6 | 47 µF 10 V electrolytic | `Capacitor_THT:CP_Radial_D5.0mm_P2.00mm` | +5V bulk near J2 (absorbs boost/USB transients) |
| U1 | TP4056 1 A Type-C charger module with DW01A protection | `Connector_PinHeader_2.54mm:PinHeader_1x04_P2.54mm_Vertical` (wire pads) | optional; pads OUT+, B+, B−, OUT− (**match pad order to your module**) |
| U2 | MT3608 boost module, **adjust to 5.0 V before connecting** | `Connector_PinHeader_2.54mm:PinHeader_1x04_P2.54mm_Vertical` (wire pads) | optional; VIN+, VIN−, VOUT+, VOUT− |
| SW17 | SS12D00 SPDT slide switch (power) | `Button_Switch_THT:SW_Slide_1P2T_CK_OS102011MS2Q` | optional; **check the pin pitch against your switch** (est.) |
| D17 | 1N5819 Schottky, 1 A 40 V | `Diode_THT:D_DO-41_SOD81_P10.16mm_Horizontal` | stops USB 5 V back-feeding the boost |
| H1–H4 | M3 mounting hole, plated, to GND | `MountingHole:MountingHole_3.2mm_M3_Pad` | corners |
| (module) | Sipeed Tang Nano 9K | plugs into J1/J2 | with 2x 1x24 male pins soldered on |
| (module) | 1.8" ST7735 128x160 SPI TFT (red, 8-pin) | plugs into J3 | |
| (cell) | 3.7 V LiPo 1000 mAh (with protection) | – | optional |

Pin-number conventions for the generic symbols: diodes use pin 1 = **K** (cathode, band) and
pin 2 = **A**, which is the same as the KiCad DO-35/DO-41 footprints (pad 1 = cathode).
Electrolytics use pin 1 = **+**. Switches use pin 1 = column side and pin 2 = diode side.

## 3. Design notes

### 3.1 Keypad matrix, ghosting, diodes and series resistors
* The scanner drives one row low at a time and reads the 4 columns, which have pull-ups. A pressed
  key connects its column to its row, so that column reads 0 while that row is active.
* **Ghosting.** Without diodes, pressing 3 keys that form three corners of a rectangle (for example
  r0c0, r0c1, r1c0) creates a sneak path. Row 1 low → r1c0 → col 0 → r0c0 → row 0 → r0c1 → col 1.
  The scanner then sees a fourth, phantom key at r1c1.
* A calculator only needs **one key at a time**, and the scanner reports one event per press
  (§7 of SPEC), so ghosting does not matter in normal use. That makes **D1–D16 optional**. Fitting
  them (about ₹1 each) gives full n-key rollover and costs nothing in performance. Diode
  orientation: **anode to the switch, cathode (band) to the row**, because current flows from the
  pulled-up column, through the key, into the low row.
* **Row contention.** Two keys pressed in the same column join two row outputs. If the rows were
  push-pull, a '1' row would be shorted to the '0' row. To prevent that, (a) the .cst sets the rows
  `OPEN_DRAIN=ON`, and (b) R1–R4 (100 Ω) cap the current at about 16 mA even if open-drain is
  removed. With one key pressed, a column's low level is about 3.3 V × 100/(100 + R_pullup), which
  is roughly 0.01 V, far below V_IL.
* **Pull-ups.** The internal FPGA pull-ups (`PULL_MODE=UP`) are enough here, with short traces and a
  1 kHz scan. R7–R10 (10 kΩ, DNP) are spare footprints for extra noise margin if keys bounce
  falsely in the case.

### 3.2 TFT
* The FPGA drives SCK/MOSI through 33 Ω series resistors at about 6.75 MHz. That rate comes from
  `spi_master` with `HALF_PERIOD = 2` at 27 MHz. CS, DC and RESET connect directly.
* **JP2 (VCC).** The common red 1.8" ST7735 board carries a 3.3 V LDO and a solder jumper "J1".
  With J1 open, feed VCC with 5 V. The board's logic still runs at 3.3 V and accepts the FPGA's
  3.3 V signals. Default is JP2 = 1-2 (+5V). Use 2-3 (+3V3) only if your module's J1 is shorted or
  the module has no regulator.
* **JP1 (backlight).** Default 1-2 lights the LED from 3V3 all the time. Position 2-3 lets the FPGA
  switch it through R11 (47 Ω), but only use that if your module limits the backlight current
  itself and draws ≤ ~16 mA at 3.3 V. Measure that first. The pin must not exceed the FPGA's I/O
  current rating. For PWM dimming with a larger current, add a PNP or P-MOSFET high-side switch in
  a later revision. That inverts the logic, so you would also invert `lcd_bl` in
  `tangnano9k_top.sv`.

### 3.3 Power: recommended design
**Baseline:** power everything from the Tang Nano's own USB-C. The module's +5V and 3V3 appear on
J2.18 and J2.24. The TFT runs from +5V (via JP2) and the pull-ups and backlight from +3V3. Total
load is roughly 100–200 mA at 5 V (est.).

**Optional handheld battery:** 1S LiPo (1000 mAh) → J4 → **U1 TP4056 + DW01A** module (charges at
up to 1 A from its own USB-C; DW01A gives over-charge, over-discharge and short protection) →
**OUT+** → **SW17** slide switch → **U2 MT3608** set to **5.0 V** → **D17 1N5819** → **+5V** (J2.18).
* Put the switch **before** the boost so that "off" also removes the boost's quiescent drain.
* **U1 OUT− is system GND.** Do not tie B− to GND, because the DW01A protection MOSFET sits
  between B− and OUT−.
* **The conflict between the 5V pin and USB.** The Tang Nano's header "5V" pin is the module's +5V
  rail, which comes from USB-C VBUS. In the Sipeed schematic text I could not find a diode between
  them, so treat it as a direct connection (**unverified**). Two problems follow if a second 5 V
  source drives that pin while USB is plugged in. (1) The PC's VBUS would feed current backwards
  into the boost output. (2) The boost could push current back into the PC's VBUS.
  * D17 blocks (1).
  * Setting the MT3608 to 5.0 V means the pin sees about 4.6–4.7 V after D17's drop. That is below
  a normal 5.0 V USB VBUS, so when USB is connected, USB supplies the load and the diode stays
  reverse-biased. This mostly solves (2).
  * **Rule for users:** slide SW17 to OFF whenever the Tang Nano's USB-C is plugged into a PC. To
  charge, plug a cable into U1's USB-C. The calculator can stay on while charging, but don't
  connect both USB ports at once.
  * The Tang Nano's regulators accept 4.6 V. The datasheet says 5 V ±10 %, so 4.5 V is the minimum.
  Do not set the boost above 5.0 V.
* Battery life (est.): 1000 mAh × 3.7 V × ~85 % ÷ (5 V × 0.15 A) ≈ 4 h.

### 3.4 Reset and extra buttons
* Reset is the on-board Tang Nano button on FPGA pin 4, and the other on-board button is pin 3.
  Both sit on the module next to the USB-C. Leave a finger cut-out in the case above them.
* FPGA pin 4 is not on the headers, so an external reset key can't be wired from the PCB without
  RTL/CST changes. If you want extra keys (SHIFT, DEL, an external RESET), use J5's IO40, IO35,
  IO41 or IO42 (3.3 V, set `PULL_MODE=UP`) and add them to the RTL.

### 3.5 Decoupling and grounding
* C1 + C2 + C6 go next to J2 pin 18 (+5V). C3 + C4 go next to J2 pin 24 (+3V3). C5 goes at J3 pin 1
  (TFT_VCC).
* The Tang Nano already decouples the FPGA on the module, so the carrier needs only bulk and local
  caps.
* Use one solid GND pour on both layers, stitched with vias. All GND returns go through J2.23. The
  mounting holes are tied to GND.

## 4. Netlist (every connection)

This table is generated from `calc.net`. "J1.5" means connector J1, pin 5.

| Net | Connections (ref.pin) |
|---|---|
| `+3V3` | C3.1, C4.1, J2.24, J5.1, JP1.1, JP2.3, R7.2, R8.2, R9.2, R10.2 |
| `+5V` | C1.1, C2.1, C6.1, D17.1, J2.18, JP2.1 |
| `BAT+` | J4.1, U1.2 |
| `BAT-` | J4.2, U1.3 |
| `BOOST_5V` | D17.2, U2.3 |
| `EXP_IO35` | J1.14, J5.4 |
| `EXP_IO40` | J1.13, J5.3 |
| `EXP_IO41` | J1.15, J5.5 |
| `EXP_IO42` | J1.16, J5.6 |
| `GND` | C1.2, C2.2, C3.2, C4.2, C5.2, C6.2, H1.1, H2.1, H3.1, H4.1, J2.23, J3.2, J5.2, U1.4, U2.2, U2.4 |
| `KEY_R0C0` | D1.2, SW1.2 |
| `KEY_R0C1` | D2.2, SW2.2 |
| `KEY_R0C2` | D3.2, SW3.2 |
| `KEY_R0C3` | D4.2, SW4.2 |
| `KEY_R1C0` | D5.2, SW5.2 |
| `KEY_R1C1` | D6.2, SW6.2 |
| `KEY_R1C2` | D7.2, SW7.2 |
| `KEY_R1C3` | D8.2, SW8.2 |
| `KEY_R2C0` | D9.2, SW9.2 |
| `KEY_R2C1` | D10.2, SW10.2 |
| `KEY_R2C2` | D11.2, SW11.2 |
| `KEY_R2C3` | D12.2, SW12.2 |
| `KEY_R3C0` | D13.2, SW13.2 |
| `KEY_R3C1` | D14.2, SW14.2 |
| `KEY_R3C2` | D15.2, SW15.2 |
| `KEY_R3C3` | D16.2, SW16.2 |
| `KP_COL0_N` | J1.9, R7.1, SW1.1, SW5.1, SW9.1, SW13.1 |
| `KP_COL1_N` | J1.10, R8.1, SW2.1, SW6.1, SW10.1, SW14.1 |
| `KP_COL2_N` | J1.11, R9.1, SW3.1, SW7.1, SW11.1, SW15.1 |
| `KP_COL3_N` | J1.12, R10.1, SW4.1, SW8.1, SW12.1, SW16.1 |
| `KP_ROW0_N` | D1.1, D2.1, D3.1, D4.1, R1.2 |
| `KP_ROW0_N_FPGA` | J1.5, R1.1 |
| `KP_ROW1_N` | D5.1, D6.1, D7.1, D8.1, R2.2 |
| `KP_ROW1_N_FPGA` | J1.6, R2.1 |
| `KP_ROW2_N` | D9.1, D10.1, D11.1, D12.1, R3.2 |
| `KP_ROW2_N_FPGA` | J1.7, R3.1 |
| `KP_ROW3_N` | D13.1, D14.1, D15.1, D16.1, R4.2 |
| `KP_ROW3_N_FPGA` | J1.8, R4.1 |
| `LCD_BL_FPGA` | J2.22, R11.1 |
| `LCD_BL_R` | JP1.3, R11.2 |
| `LCD_CS_N` | J2.19, J3.3 |
| `LCD_DC` | J2.20, J3.5 |
| `LCD_MOSI` | J3.6, R6.2 |
| `LCD_MOSI_FPGA` | J2.10, R6.1 |
| `LCD_RST_N` | J2.21, J3.4 |
| `LCD_SCK` | J3.7, R5.2 |
| `LCD_SCK_FPGA` | J2.11, R5.1 |
| `TFT_LED` | J3.8, JP1.2 |
| `TFT_VCC` | C5.1, J3.1, JP2.2 |
| `VBAT_OUT` | SW17.1, U1.1 |
| `VBAT_SW` | SW17.2, U2.1 |

Pins left unconnected on purpose: J1.1–4, J1.17–24 and J2.1–9, J2.12–17 (HDMI, 1.8 V or TF-card
pins), plus SW17.3 (the OFF throw).

### Keypad key ↔ switch ↔ code (SPEC §7)

| | col0 (`KP_COL0_N`, FPGA 29) | col1 (30) | col2 (33) | col3 (34) |
|---|---|---|---|---|
| **row0** (`KP_ROW0_N`, FPGA 25) | SW1 "7" 0x7 | SW2 "8" 0x8 | SW3 "9" 0x9 | SW4 "÷" 0xD |
| **row1** (26) | SW5 "4" 0x4 | SW6 "5" 0x5 | SW7 "6" 0x6 | SW8 "×" 0xC |
| **row2** (27) | SW9 "1" 0x1 | SW10 "2" 0x2 | SW11 "3" 0x3 | SW12 "−" 0xB |
| **row3** (28) | SW13 "C" 0xF | SW14 "0" 0x0 | SW15 "=" 0xE | SW16 "+" 0xA |

## 5. Regenerating the netlist
```
pip install --break-system-packages skidl     # tested with SKiDL 3.0.0, no KiCad libraries needed
python3 pcb/calc_skidl.py                     # writes pcb/calc.net (KiCad "version D" netlist)
```
SKiDL prints warnings that it can't find the KiCad symbol/footprint libraries. These are harmless:
every part is defined inline. In KiCad, use **PCB Editor → File → Import → Netlist… → calc.net**,
and the footprints load from KiCad's stock libraries by name. The schematic itself still has to be
drawn by hand in Eeschema if your college wants a schematic sheet; see `layout.md` §5.

## Sources
See `fpga/pinmap.md` (Tang Nano 9K pinout) and `pcb/bom.md` (part prices). TP4056/DW01A
characteristics: https://robocraze.com/products/tp4056-battery-charger-c-type-module-with-protection-1.
Tang Nano 9K power input (Type-C 5 V ±10 % 0.5 A): https://aws.robu.in/wp-content/uploads/2024/04/Datasheet-14.pdf

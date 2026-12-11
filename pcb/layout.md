# PG-16 Calculator: PCB layout guide and KiCad tutorial

Board: **2-layer FR-4, 1.6 mm, 1 oz copper, HASL, 90 x 150 mm, 6 mm corner radius**. All parts
are through-hole so a student can solder them by hand. Coordinates below are in mm with the
**origin at the top-left corner** of the board, X to the right and Y downward, which is KiCad's
default direction. Module outlines marked **est.** must be checked with calipers on the parts
you actually buy.

## 1. Floor plan (top view, recommended "Option A": everything on the top side)

```
 x=0                                                     x=90
 ┌───────────────────────────────────────────────────────────┐ y=0
 │(H1)   ┌──USB-C──┐                                    (H2) │
 │       │ S2   S1 │      J3 ▓▓▓▓▓▓▓▓ (TFT header)          │
 │       │ J1    J2│   ┌──────────────────────────┐   JP2   │
 │J5     │ :  TANG :R5 │                          │   JP1   │
 │:      │ :  NANO :R6 │  1.8" ST7735 TFT module  │   C5    │
 │:      │ :   9K  :R11│  128 x 160 (portrait)    │         │
 │:      │ :       :C3 │  approx. 34 x 56 mm est. │         │
 │       │ :  LEDs :C4 │                          │         │
 │       │ :       :C1 │                          │         │
 │       │ :       :C2 │                          │         │
 │       │ :       :C6 └──────────────────────────┘         │
 │       └─────────┘  D17                                   │
 │   R1 R2 R3 R4                                       SW17 ═╡ y≈76 (slide switch on edge)
 │      ┌────┐  ┌────┐  ┌────┐  ┌────┐                      │ y=82
 │      │ 7  │  │ 8  │  │ 9  │  │ ÷  │   key centres y=88   │
 │      └────┘  └────┘  └────┘  └────┘                      │
 │      ┌────┐  ┌────┐  ┌────┐  ┌────┐                      │
 │      │ 4  │  │ 5  │  │ 6  │  │ ×  │   y=105              │
 │      └────┘  └────┘  └────┘  └────┘                      │
 │      ┌────┐  ┌────┐  ┌────┐  ┌────┐                      │
 │      │ 1  │  │ 2  │  │ 3  │  │ −  │   y=122              │
 │      └────┘  └────┘  └────┘  └────┘                      │
 │      ┌────┐  ┌────┐  ┌────┐  ┌────┐                      │
 │      │ C  │  │ 0  │  │ =  │  │ +  │   y=139              │
 │(H3)  └────┘  └────┘  └────┘  └────┘                 (H4) │
 └──────────────────[U1 TP4056 USB-C, back side]─────────────┘ y=150
        x=19.5   x=36.5   x=53.5   x=70.5   (17 mm pitch)
```

### 1.1 Placement table

| Ref | Position (centre or pin 1) | Side | Notes |
|---|---|---|---|
| H1–H4 | (4.5, 4.5), (85.5, 4.5), (4.5, 145.5), (85.5, 145.5) | – | M3, 3.2 mm drill, Ø6 mm pad |
| J1 | pin 1 at (10.16, 10.00), vertical, pins downward to (10.16, 68.42) | top | Tang Nano left row; USB-C points to the top edge |
| J2 | pin 1 at (33.02, 10.00), vertical | top | **22.86 mm from J1 (est., measure your module)** |
| Tang Nano outline | ≈ x 8.6–34.6, y 4.2–74.2 (70 x 26 mm) | top | draw this on F.Fab/F.SilkS so nothing else lands under it. Its USB-C sits ~4 mm from the top edge, which leaves room for the case cut-out |
| J3 | pin 1 at (50.0, 12.0), horizontal, pins toward +X | top | TFT socket. Module ≈ x 42–76, y 8–64 (**est.**; the red 1.8" boards vary, so measure the hole and header positions) |
| R5, R6, R11 | vertical, x ≈ 37–40, y 14–30 | top | between J2 and the TFT, kept short |
| C1, C2, C6, D17 | x ≈ 36–41, y 48–60 | top | next to J2.18 (+5V, y = 53.18) |
| C3, C4 | x ≈ 36–41, y 62–70 | top | next to J2.24 (+3V3, y = 68.42) |
| C5, JP1, JP2 | x ≈ 80–87, y 15–40 | top | right of the TFT, reachable for jumper shunts |
| J5 | pin 1 at (3.5, 40.5), vertical | top | expansion, next to J1.13–16 |
| R1–R4 | horizontal row, x 12–34, y ≈ 78 | top | directly below J1.5–J1.8 |
| SW1–SW16 | centres x = 19.5 / 36.5 / 53.5 / 70.5, y = 88 / 105 / 122 / 139 | top | 17 mm pitch (15–18 mm all work; 17 mm suits 12 mm caps) |
| D1–D16 | one per key, lying flat in the 5 mm gap to the right of each switch, oriented vertically | top | band (cathode) toward the row trace |
| R7–R10 | near the top of each column, y ≈ 80 | top | DNP |
| SW17 | at the right edge (x ≈ 86, y ≈ 76), lever overhanging the edge | top | power switch |
| U1, U2, J4 | back side, under the keypad. U1's USB-C flush with the bottom edge (y = 150), centred | **bottom** | attach the modules with double-sided foam tape and short wires to their 4-pad footprints. The LiPo goes in the case's rear compartment |

**Option B** (cleaner front panel): put J1/J2 on the **back** under the screen area and centre
the TFT. The Tang Nano's LEDs and S1/S2 buttons then face the back, and the case needs openings
there. Keep the left/right mirroring in mind: on the back side the module flips, so J1 moves to
the right when viewed from the front. KiCad does this automatically when you flip a footprint
(press `F`). **Do not** hand-mirror the pin numbers.

## 2. Routing rules

| Item | Value |
|---|---|
| Signal traces (keypad, SPI, control) | **0.30 mm** (12 mil). JLCPCB/Indian fabs can do 0.127 mm, but 0.3 mm is easier to repair |
| +5V, +3V3, VBAT, BOOST_5V | **0.8–1.0 mm** (enough for 1 A at a 10 °C rise on 1 oz outer copper, est. via the IPC-2221 calculator) |
| Clearance | 0.25 mm (0.3 mm to the pour) |
| Vias | 0.6 mm pad / 0.3 mm drill |
| GND | solid pour on **both** layers, thermal reliefs on THT pads, stitching vias every ~10 mm, especially around the SPI lines and the board edge |
| SPI (SCK/MOSI) | keep under 60 mm, route on the top layer over the bottom GND pour, R5/R6 right at J2, and don't route SCK alongside MOSI for long distances |
| Keypad | rows on the top layer as horizontal runs, columns on the bottom layer as vertical runs. This classic matrix routing needs almost no vias |
| Boost module wiring | keep the VOUT+ → D17 → C6 → J2.18 loop short |

## 3. Silkscreen

* Key labels: centre a 3 mm text **under** each key outline (or inside the outline if using 6x6
  switches with keycaps): `7 8 9 ÷ / 4 5 6 × / 1 2 3 − / C 0 = +`. KiCad's built-in font
  includes the Unicode glyphs ÷ (U+00F7), × (U+00D7) and − (U+2212). If one shows as a box, use
  `/`, `x` and `-` instead.
* Also label: J3 pin names (VCC GND CS RST A0 SDA SCK LED), JP1 "BL: 1-2 ON / 2-3 FPGA", JP2
  "TFT VCC: 1-2 5V / 2-3 3V3", "SW17 BATT ON/OFF", "TURN BATT OFF WHEN USB CONNECTED", "U1 OUT+ B+
  B- OUT-", "U2 IN+ IN- OUT+ OUT- (set 5.0 V)", the battery polarity at J4, and the pin-1 marks and
  "USB ↑" arrow for the Tang Nano.
* Project name, team names, college, "PG-16 CALC rev 1.0", and the date.

## 4. Mechanical stack heights (est.)
Tang Nano on a female socket: socket ~8.5 mm + module ~5 mm (USB-C) ≈ **14 mm** above the PCB.
TFT on a female socket: ~8.5 mm + module + glass ≈ **13 mm**. 12x12x7.3 switches + caps ≈
**10–12 mm**. Design the case lid at about 15 mm above the PCB top. Use 6x6 mm switches with
longer stems if you want a thinner case.

## 5. KiCad 8 / 9 step-by-step tutorial

KiCad is free from https://www.kicad.org/download/. The steps are the same in 8 and 9.

### Step 0: project
1. **File → New Project** → `pg16_calc`. This creates `.kicad_sch` and `.kicad_pcb`.

### Step 1: schematic (Eeschema)
1. **Place symbols** (`A` key). Use the standard libraries:
   * `Connector_Generic:Conn_01x24` ×2 (J1, J2). Set the pin names to the FPGA numbers from `fpga/pinmap.md`.
   * `Connector_Generic:Conn_01x08` (J3), `Conn_01x06` (J5), `Conn_01x02` (J4), `Conn_01x04` ×2 (U1, U2 pads).
   * `Jumper:Jumper_3_Bridged12` ×2 (JP1, JP2).
   * `Switch:SW_Push` ×16, `Switch:SW_SPDT` (SW17).
   * `Diode:1N4148` ×16, `Diode:1N5819` (D17).
   * `Device:R` ×11, `Device:C` ×3, `Device:C_Polarized` ×3.
   * `Mechanical:MountingHole_Pad` ×4.
2. Wire every connection exactly as in `schematic.md` §4. Use **net labels** (`L`) with the same
   names, such as `KP_ROW0_N` or `LCD_SCK`, instead of long wires. Use the power symbols `+5V`,
   `+3V3` and `GND` from the `power` library.
3. Add **`power:PWR_FLAG`** on +5V, +3V3 and GND, because those come from the module connector.
   Otherwise ERC will complain that they are "not driven".
4. **Tools → Annotate Schematic**. Refs should match `schematic.md`. Lock them by numbering
   manually if needed.
5. **Inspect → Electrical Rules Checker**. Fix everything except unconnected J1/J2 pins: mark
   those with the no-connect flag (`Q`).
6. **Tools → Assign Footprints**. Use the footprint names in `schematic.md` §2.
   *Shortcut:* if you skip drawing the schematic, open the PCB editor and use **File → Import →
   Netlist…** with `pcb/calc.net` from `calc_skidl.py`. You still get a correct, DRC-checkable
   board, but no schematic sheet for the report.

### Step 2: PCB setup (Pcbnew)
1. **Tools → Update PCB from Schematic** (F8). All footprints land in a pile.
2. **File → Board Setup → Design Rules → Constraints**: minimum clearance 0.2 mm, minimum
   track 0.2 mm, minimum via 0.6/0.3, minimum hole 0.3 mm, copper-to-edge 0.5 mm. That is safely
   inside JLCPCB's and Lion Circuits' 2-layer capabilities. Under **Net Classes**, create `Power`
   (track 0.9 mm) and assign `+5V`, `+3V3`, `VBAT_OUT`, `VBAT_SW` and `BOOST_5V` to it. Default
   class: 0.3 mm.
3. **Board outline:** select layer **Edge.Cuts**. Draw a rectangle from (0,0) to (90,150), then
   use **right-click → Shape Modification → Fillet Lines** with a 6 mm radius. (KiCad 9 also has a
   rectangle tool with a corner radius.)

### Step 3: placement
1. Select each footprint, press `E`, and type the X/Y from the table in §1.1. Set
   **View → Grid** to 0.5 mm, or 2.54 mm for the sockets.
2. Before you route, **print the board at 1:1** (File → Print, scale 1:1). Press the Tang Nano,
   TFT and a switch onto the paper to confirm the 22.86 mm row spacing and the module outlines.
3. Check in the **3D viewer** (`Alt+3`) that nothing collides with the modules.

### Step 4: routing
1. Press `X` to route. Keypad rows go on F.Cu and columns on B.Cu (switch layers with `V` to drop a via).
2. Route the SPI and control signals from J2 to J3, then power at 0.9 mm.
3. **Ground pour:** **Place → Add Filled Zone** on F.Cu, net GND, around the whole board. Repeat
   for B.Cu. Press `B` to fill. Add stitching vias with **Place → Via** on the GND net.

### Step 5: DRC
1. **Inspect → Design Rules Checker** → *Run DRC* with "Test for parity between PCB and
   schematic" ticked.
2. You need **0 errors and 0 unconnected items**. Silkscreen-overlap warnings may be acceptable,
   but review each one.

### Step 6: Gerbers and drill files
1. **File → Fabrication Outputs → Gerbers (.gbr)**. Plot the layers F.Cu, B.Cu, F.Silkscreen,
   B.Silkscreen, F.Mask, B.Mask and Edge.Cuts into the folder `gerbers/`. Options: "Use Protel
   filename extensions" ON, "Subtract soldermask from silkscreen" ON.
2. In the same dialog, click **Generate Drill Files…**: Excellon, units mm, "PTH and NPTH in a
   single file" OFF (both work), map file Gerber X2.
3. Zip the `gerbers/` folder and upload it to the fab, such as JLCPCB or Lion Circuits. Check the
   online Gerber viewer before paying.
4. Order options: 2 layers, 1.6 mm, HASL (lead-free optional), any solder-mask colour (green is
   cheapest and fastest), quantity 5. See `bom.md` §2 for prices.

### Step 7: assembly order
Solder low parts first: resistors and diodes, then switches, capacitors, sockets and jumpers.
Solder the female sockets **with the module plugged in** so they come out perfectly aligned. Set
the MT3608 to 5.0 V with a multimeter **before** you wire it to D17. Do the first power-up from
USB only, with the TFT and Tang Nano removed. Measure 5 V at J2.18 and 3.3 V at J2.24, then plug
the modules in.

## 6. Optional 3D-printed case
* Two shells in PLA/PETG with 2 mm walls. Fix the PCB on four M3 x 10 mm brass standoffs at
  H1–H4 (or M3 heat-set inserts in the bottom shell).
* Top shell openings: a TFT window the size of the active area (≈ 28 x 35 mm for a 1.8" 128x160
  panel, **est.**, measure your panel); 16 round holes Ø13 mm on the same 17 mm grid for 12 mm
  round caps (Ø ~11.5–12 mm, est.); a slot for the Tang Nano's 6 LEDs; two Ø3 mm pin-holes over
  S1/S2.
* Side and edge cut-outs: Tang Nano USB-C (top edge), TP4056 USB-C (bottom edge), SW17 slide
  switch (right edge).
* Bottom shell: a pocket for the LiPo (≈ 35 x 29 x 4 mm for the listed 1000 mAh cell, est.)
  with a foam pad. **Never** press a LiPo under a screw boss.
* Model the case in FreeCAD or Fusion 360. KiCad can export the board as STEP (**File → Export →
  STEP**) so the case fits the real component heights.

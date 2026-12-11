#!/usr/bin/env python3
"""
calc_skidl.py - SKiDL description of the PG-16 calculator carrier PCB.

Generates pcb/calc.net (KiCad netlist, s-expression "version D" format) WITHOUT
needing KiCad symbol libraries: every part is defined inline with tool=SKIDL.
Footprint strings are standard KiCad 8/9 library names, so once you import the
netlist into KiCad's PCB editor (File > Import > Netlist) the footprints load
from the stock libraries.

Run:   python3 pcb/calc_skidl.py        (from the repo root or from pcb/)
Needs: pip install --break-system-packages skidl   (tested with SKiDL 3.0.0)

Must match fpga/tangnano9k.cst and pcb/schematic.md.
"""
import os
import logging
from skidl import Part, Pin, Net, SKIDL, TEMPLATE, generate_netlist, ERC

HERE = os.path.dirname(os.path.abspath(__file__))

# ---------------------------------------------------------------------------
# Footprints (KiCad 8/9 standard libraries)
# ---------------------------------------------------------------------------
FP_SOCK24 = "Connector_PinSocket_2.54mm:PinSocket_1x24_P2.54mm_Vertical"
FP_SOCK8 = "Connector_PinSocket_2.54mm:PinSocket_1x08_P2.54mm_Vertical"
FP_SOCK6 = "Connector_PinSocket_2.54mm:PinSocket_1x06_P2.54mm_Vertical"
FP_HDR3 = "Connector_PinHeader_2.54mm:PinHeader_1x03_P2.54mm_Vertical"
FP_HDR4 = "Connector_PinHeader_2.54mm:PinHeader_1x04_P2.54mm_Vertical"
FP_SW12 = "Button_Switch_THT:SW_PUSH_12mm"
FP_SW6 = "Button_Switch_THT:SW_PUSH_6mm"  # alternative for 6x6 switches
FP_D35 = "Diode_THT:D_DO-35_SOD27_P7.62mm_Horizontal"
FP_D41 = "Diode_THT:D_DO-41_SOD81_P10.16mm_Horizontal"
FP_R = "Resistor_THT:R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal"
FP_C = "Capacitor_THT:C_Disc_D5.0mm_W2.5mm_P5.00mm"
FP_CP = "Capacitor_THT:CP_Radial_D5.0mm_P2.00mm"
FP_JST2 = "Connector_JST:JST_PH_B2B-PH-K_1x02_P2.00mm_Vertical"
FP_SLIDE = "Button_Switch_THT:SW_Slide_1P2T_CK_OS102011MS2Q"  # verify vs SS12D00 pitch
FP_HOLE = "MountingHole:MountingHole_3.2mm_M3_Pad"

# ---------------------------------------------------------------------------
# Generic part templates (no KiCad symbol library needed)
# ---------------------------------------------------------------------------
def _pins(n, names=None):
    names = names or [str(i) for i in range(1, n + 1)]
    return [Pin(num=str(i + 1), name=names[i]) for i in range(n)]


def tmpl(name, prefix, npins, fp, names=None, desc=""):
    return Part(tool=SKIDL, name=name, ref_prefix=prefix, footprint=fp,
                pins=_pins(npins, names), dest=TEMPLATE, description=desc)


R_T = tmpl("R", "R", 2, FP_R, desc="Resistor")
C_T = tmpl("C", "C", 2, FP_C, desc="Ceramic capacitor")
CP_T = tmpl("C_Polarized", "C", 2, FP_CP, ["+", "-"], "Electrolytic capacitor")
D_T = tmpl("D", "D", 2, FP_D35, ["K", "A"], "Diode (pin1=K cathode, pin2=A anode)")
DS_T = tmpl("D_Schottky", "D", 2, FP_D41, ["K", "A"], "Schottky diode")
SW_T = tmpl("SW_Push", "SW", 2, FP_SW12, desc="Tactile switch 12x12 mm")

def mk(t, ref, value, fp=None):
    p = t(ref=ref, value=value)
    if fp:
        p.footprint = fp
    return p

# ---------------------------------------------------------------------------
# Nets
# ---------------------------------------------------------------------------
GND = Net("GND")
V5 = Net("+5V")          # Tang Nano 5V pin (= USB VBUS on the module, see schematic.md)
V3 = Net("+3V3")         # Tang Nano 3V3 output pin
kp_row_fpga = [Net(f"KP_ROW{i}_N_FPGA") for i in range(4)]
kp_row = [Net(f"KP_ROW{i}_N") for i in range(4)]
kp_col = [Net(f"KP_COL{i}_N") for i in range(4)]
lcd_sck_f, lcd_mosi_f = Net("LCD_SCK_FPGA"), Net("LCD_MOSI_FPGA")
lcd_sck, lcd_mosi = Net("LCD_SCK"), Net("LCD_MOSI")
lcd_cs, lcd_dc, lcd_rst = Net("LCD_CS_N"), Net("LCD_DC"), Net("LCD_RST_N")
lcd_bl_f, lcd_bl_r = Net("LCD_BL_FPGA"), Net("LCD_BL_R")
tft_led, tft_vcc = Net("TFT_LED"), Net("TFT_VCC")
exp = {p: Net(f"EXP_IO{p}") for p in (40, 35, 41, 42)}
bat_p, bat_n = Net("BAT+"), Net("BAT-")
vbat_out, vbat_sw, boost5 = Net("VBAT_OUT"), Net("VBAT_SW"), Net("BOOST_5V")

# ---------------------------------------------------------------------------
# J1 / J2 : Tang Nano 9K sockets. Pin 1 = end nearest the USB-C connector.
# Order verified against LiteX-boards sipeed_tang_nano_9k.py _connectors and
# the Sipeed pinmap image (see fpga/pinmap.md).
# ---------------------------------------------------------------------------
J1_FPGA = [38, 37, 36, 39, 25, 26, 27, 28, 29, 30, 33, 34,
           40, 35, 41, 42, 51, 53, 54, 55, 56, 57, 68, 69]
J2_FPGA = [63, 86, 85, 84, 83, 82, 81, 80, 79, 77, 76, 75,
           74, 73, 72, 71, 70, "5V", 48, 49, 31, 32, "GND", "3V3"]

J1 = Part(tool=SKIDL, name="TangNano9K_Left", ref="J1", ref_prefix="J",
          value="TN9K_LEFT_1x24", footprint=FP_SOCK24,
          pins=[Pin(num=str(i + 1), name=f"IO{p}") for i, p in enumerate(J1_FPGA)])
J2 = Part(tool=SKIDL, name="TangNano9K_Right", ref="J2", ref_prefix="J",
          value="TN9K_RIGHT_1x24", footprint=FP_SOCK24,
          pins=[Pin(num=str(i + 1), name=(f"IO{p}" if isinstance(p, int) else p))
                for i, p in enumerate(J2_FPGA)])

def jpin(conn, table, fpga):
    return conn[str(table.index(fpga) + 1)]

# Keypad: rows on FPGA 25..28, columns on 29,30,33,34 (all bank 2, 3.3 V)
for i, f in enumerate((25, 26, 27, 28)):
    kp_row_fpga[i] += jpin(J1, J1_FPGA, f)
for i, f in enumerate((29, 30, 33, 34)):
    kp_col[i] += jpin(J1, J1_FPGA, f)
for f, n in exp.items():
    n += jpin(J1, J1_FPGA, f)

# LCD on the right header (bank 1 / bank 2, 3.3 V)
lcd_mosi_f += jpin(J2, J2_FPGA, 77)
lcd_sck_f += jpin(J2, J2_FPGA, 76)
lcd_cs += jpin(J2, J2_FPGA, 48)
lcd_dc += jpin(J2, J2_FPGA, 49)
lcd_rst += jpin(J2, J2_FPGA, 31)
lcd_bl_f += jpin(J2, J2_FPGA, 32)
V5 += jpin(J2, J2_FPGA, "5V")
GND += jpin(J2, J2_FPGA, "GND")
V3 += jpin(J2, J2_FPGA, "3V3")

# ---------------------------------------------------------------------------
# Keypad matrix SW1..SW16 with optional series diodes D1..D16
#   COL --- SW --- (A)D(K) --- ROW      (cathode/band toward the row line)
# If diodes are not fitted, bridge each D footprint with a wire link.
# ---------------------------------------------------------------------------
LABELS = [["7", "8", "9", "DIV"],
          ["4", "5", "6", "MUL"],
          ["1", "2", "3", "SUB"],
          ["C", "0", "EQ", "ADD"]]
for r in range(4):
    for c in range(4):
        k = r * 4 + c + 1
        sw = mk(SW_T, f"SW{k}", f"KEY_{LABELS[r][c]}")
        d = mk(D_T, f"D{k}", "1N4148")
        mid = Net(f"KEY_R{r}C{c}")
        kp_col[c] += sw[1]
        mid += sw[2], d["A"]
        kp_row[r] += d["K"]

# Row series resistors R1..R4 (100R), SPI series R5/R6 (33R)
for i in range(4):
    r = mk(R_T, f"R{i + 1}", "100")
    kp_row_fpga[i] += r[1]
    kp_row[i] += r[2]
r5 = mk(R_T, "R5", "33"); lcd_sck_f += r5[1]; lcd_sck += r5[2]
r6 = mk(R_T, "R6", "33"); lcd_mosi_f += r6[1]; lcd_mosi += r6[2]
# Optional external column pull-ups R7..R10 (10k, DNP by default)
for i in range(4):
    r = mk(R_T, f"R{i + 7}", "10k_DNP")
    kp_col[i] += r[1]
    V3 += r[2]
# Backlight series resistor R11 (47R) from the FPGA pin to JP1
r11 = mk(R_T, "R11", "47"); lcd_bl_f += r11[1]; lcd_bl_r += r11[2]

# ---------------------------------------------------------------------------
# TFT header J3 (1.8" ST7735 red module: VCC GND CS RESET A0 SDA SCK LED)
# ---------------------------------------------------------------------------
J3 = Part(tool=SKIDL, name="ST7735_1x08", ref="J3", ref_prefix="J",
          value="TFT_1.8in_ST7735", footprint=FP_SOCK8,
          pins=_pins(8, ["VCC", "GND", "CS", "RESET", "A0", "SDA", "SCK", "LED"]))
tft_vcc += J3[1]; GND += J3[2]; lcd_cs += J3[3]; lcd_rst += J3[4]
lcd_dc += J3[5]; lcd_mosi += J3[6]; lcd_sck += J3[7]; tft_led += J3[8]

# JP1 backlight select: 1-2 = always on (3V3), 2-3 = FPGA lcd_bl via R11
JP1 = Part(tool=SKIDL, name="Jumper_3_Bridged12", ref="JP1", ref_prefix="JP",
           value="BL_SEL", footprint=FP_HDR3, pins=_pins(3))
V3 += JP1[1]; tft_led += JP1[2]; lcd_bl_r += JP1[3]
# JP2 TFT supply select: 1-2 = +5V (module regulator, J1 on module open),
#                        2-3 = +3V3 (only if module jumper J1 is shorted)
JP2 = Part(tool=SKIDL, name="Jumper_3_Bridged12", ref="JP2", ref_prefix="JP",
           value="TFT_VCC_SEL", footprint=FP_HDR3, pins=_pins(3))
V5 += JP2[1]; tft_vcc += JP2[2]; V3 += JP2[3]

# Expansion header J5
J5 = Part(tool=SKIDL, name="EXP_1x06", ref="J5", ref_prefix="J", value="EXPANSION",
          footprint=FP_SOCK6, pins=_pins(6, ["3V3", "GND", "IO40", "IO35", "IO41", "IO42"]))
V3 += J5[1]; GND += J5[2]
exp[40] += J5[3]; exp[35] += J5[4]; exp[41] += J5[5]; exp[42] += J5[6]

# Decoupling
c1 = mk(CP_T, "C1", "10uF_16V"); V5 += c1["+"]; GND += c1["-"]
c2 = mk(C_T, "C2", "100nF"); V5 += c2[1]; GND += c2[2]
c3 = mk(CP_T, "C3", "10uF_16V"); V3 += c3["+"]; GND += c3["-"]
c4 = mk(C_T, "C4", "100nF"); V3 += c4[1]; GND += c4[2]
c5 = mk(C_T, "C5", "100nF"); tft_vcc += c5[1]; GND += c5[2]
c6 = mk(CP_T, "C6", "47uF_10V"); V5 += c6["+"]; GND += c6["-"]

# ---------------------------------------------------------------------------
# Optional battery power: LiPo -> TP4056 module -> slide switch -> MT3608 (5.0 V)
# -> 1N5819 -> +5V (Tang Nano 5V pin). Modules are wired to 4-pad footprints.
# ---------------------------------------------------------------------------
J4 = Part(tool=SKIDL, name="BAT_JST_PH2", ref="J4", ref_prefix="J", value="LiPo_1S",
          footprint=FP_JST2, pins=_pins(2, ["BAT+", "BAT-"]))
bat_p += J4[1]; bat_n += J4[2]
U1 = Part(tool=SKIDL, name="TP4056_Module", ref="U1", ref_prefix="U",
          value="TP4056_TypeC_DW01", footprint=FP_HDR4,
          pins=_pins(4, ["OUT+", "B+", "B-", "OUT-"]))
vbat_out += U1[1]; bat_p += U1[2]; bat_n += U1[3]; GND += U1[4]
SW17 = Part(tool=SKIDL, name="SW_SPDT", ref="SW17", ref_prefix="SW",
            value="SS12D00_POWER", footprint=FP_SLIDE, pins=_pins(3))
vbat_out += SW17[1]; vbat_sw += SW17[2]   # pin 3 unconnected (OFF)
U2 = Part(tool=SKIDL, name="MT3608_Module", ref="U2", ref_prefix="U",
          value="MT3608_set_5V0", footprint=FP_HDR4,
          pins=_pins(4, ["VIN+", "VIN-", "VOUT+", "VOUT-"]))
vbat_sw += U2[1]; GND += U2[2]; boost5 += U2[3]; GND += U2[4]
D17 = mk(DS_T, "D17", "1N5819"); boost5 += D17["A"]; V5 += D17["K"]

# Mounting holes (pad connected to GND)
for i in range(1, 5):
    h = Part(tool=SKIDL, name="MountingHole_Pad", ref=f"H{i}", ref_prefix="H",
             value="M3", footprint=FP_HOLE, pins=_pins(1))
    GND += h[1]

if __name__ == "__main__":
    logging.getLogger().setLevel(logging.ERROR)
    out = os.path.join(HERE, "calc.net")
    generate_netlist(file_=out)
    print("wrote", out)

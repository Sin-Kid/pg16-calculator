#!/usr/bin/env python3
"""Generate pg16_calc.kicad_pcb from ../calc.net with the KiCad pcbnew API.

Places every footprint (positions follow ../layout.md, adjusted so courtyards
don't collide), assigns nets to pads, draws the 90 x 150 mm outline with
rounded corners, silkscreen (key labels, module outlines), GND pours on both
layers and net classes. Routing is done afterwards by Freerouting (route.sh).
Coordinates are in mm, origin = top-left corner of the board, y grows down.
"""
import re, sys, os
import pcbnew

HERE = os.path.dirname(os.path.abspath(__file__))
NET  = os.path.join(HERE, "..", "calc.net")
OUT  = os.path.join(HERE, "pg16_calc.kicad_pcb")
LIB  = "/usr/share/kicad/footprints"
OX, OY = 50.0, 50.0          # place the board at (50,50) mm on the sheet

FP_RENAME = {                # netlist name -> name in the KiCad library
    "SW_PUSH_12mm": "SW_PUSH-12mm",
    "SW_Slide_1P2T_CK_OS102011MS2Q": "SW_Slide_SPDT_Straight_CK_OS102011MS2Q",
}

def mm(v):  return pcbnew.FromMM(v)
def pt(x, y): return pcbnew.VECTOR2I(mm(OX + x), mm(OY + y))

# ------------------------------------------------------------ netlist parse
s = open(NET).read()
comps = re.findall(r'\(comp\s+\(ref "([^"]+)"\)\s+\(value "([^"]*)"\).*?\(footprint "([^"]+)"\)', s, re.S)
nets = {}
for m in re.finditer(r'\(net\s+\(code (\d+)\)\s+\(name "([^"]+)"\)(.*?)(?=\(net\s+\(code|\Z)', s, re.S):
    nodes = re.findall(r'\(node\s+\(ref "([^"]+)"\)\s+\(pin "([^"]+)"\)', m.group(3))
    nets[m.group(2)] = nodes

# ------------------------------------------------------------ placement
# anchor "pad1": (x, y) is where pad 1 lands; "center": centre of all pads.
P = {}
def put(ref, x, y, rot=0, anchor="pad1", side="F"):
    P[ref] = (x, y, rot, anchor, side)

for i, (x, y) in enumerate([(4.5, 4.5), (85.5, 4.5), (4.5, 145.5), (85.5, 145.5)]):
    put(f"H{i+1}", x, y, anchor="center")
put("J1", 10.16, 10.0)                      # Tang Nano left row (pins go down)
put("J2", 33.02, 10.0)                      # Tang Nano right row (22.86 mm est.)
put("J3", 50.0, 10.0, rot=90)               # TFT 8-pin socket, pins toward +X
put("J5", 3.5, 40.5)                        # expansion header
# keypad row resistors, vertical, in the left margin next to J1.5-J1.8
put("R1", 2.5, 14.0, rot=-90);  put("R2", 6.0, 14.0, rot=-90)
put("R3", 2.5, 27.0, rot=-90);  put("R4", 6.0, 27.0, rot=-90)
# SPI series resistors + backlight resistor between J2 and the TFT
put("R5", 37.0, 14.0, rot=-90); put("R6", 40.5, 14.0, rot=-90)
put("R11", 37.0, 27.0, rot=-90)
# power decoupling column next to J2
put("C1", 39.5, 41.0, rot=-90, anchor="center")
put("C2", 39.5, 46.5, rot=-90)
put("C6", 39.5, 57.0, rot=-90, anchor="center")
put("C3", 39.5, 63.6, rot=-90, anchor="center")
put("C4", 39.5, 68.0, rot=-90)
# jumpers + TFT decoupling to the right of the TFT
put("JP1", 84.0, 16.0); put("JP2", 84.0, 26.0); put("C5", 84.0, 36.0, rot=-90)
# battery path near the power switch
put("SW17", 84.0, 76.0, rot=90, anchor="center")
put("D17", 66.0, 71.5)
# battery modules (4-pad footprints, modules taped on the back) + LiPo connector
put("U1", 4.0, 84.0); put("U2", 4.0, 98.0); put("J4", 4.0, 114.0)
# DNP column pull-ups, vertical in the right margin
for i, y in enumerate([84.0, 98.0, 112.0, 126.0]):
    put(f"R{7+i}", 83.0, y, rot=-90)
# 4x4 keypad: SW1..SW16 row-major (7 8 9 / , 4 5 6 *, 1 2 3 -, C 0 = +)
KX = [19.5, 36.5, 53.5, 70.5]; KY = [90.0, 107.0, 124.0, 141.0]
for r in range(4):
    for c in range(4):
        n = r * 4 + c + 1
        put(f"SW{n}", KX[c], KY[r], anchor="center")
        put(f"D{n}", KX[c], KY[r] - 8.6, anchor="center")   # diode in the gap above the key

# ------------------------------------------------------------ build board
board = pcbnew.BOARD()
ds = board.GetDesignSettings()
ds.SetCopperLayerCount(2)

netinfo = {}
for name in nets:
    ni = pcbnew.NETINFO_ITEM(board, name)
    board.Add(ni)
    netinfo[name] = ni
pad_net = {(r, p): n for n, nodes in nets.items() for (r, p) in nodes}

def load_fp(fpid):
    lib, name = fpid.split(":")
    name = FP_RENAME.get(name, name)
    fp = pcbnew.FootprintLoad(os.path.join(LIB, lib + ".pretty"), name)
    if fp is None:
        sys.exit(f"footprint not found: {fpid}")
    return fp

missing = []
for ref, val, fpid in comps:
    fp = load_fp(fpid)
    fp.SetReference(ref); fp.SetValue(val)
    board.Add(fp)
    if ref not in P:
        missing.append(ref); continue
    x, y, rot, anchor, side = P[ref]
    fp.SetOrientationDegrees(rot)
    fp.SetPosition(pt(0, 0))
    pads = list(fp.Pads())
    if anchor == "pad1":
        p1 = [p for p in pads if p.GetNumber() == "1"] or pads
        ref_pt = p1[0].GetPosition()
    else:
        xs = [p.GetPosition().x for p in pads]; ys = [p.GetPosition().y for p in pads]
        ref_pt = pcbnew.VECTOR2I((min(xs) + max(xs)) // 2, (min(ys) + max(ys)) // 2)
    target = pt(x, y)
    fp.Move(pcbnew.VECTOR2I(target.x - ref_pt.x, target.y - ref_pt.y))
    for p in fp.Pads():
        n = pad_net.get((ref, p.GetNumber()))
        if n: p.SetNet(netinfo[n])
if missing:
    print("WARNING: no placement for", missing)

# ------------------------------------------------------------ outline
W, H, R = 90.0, 150.0, 6.0
def seg(layer, a, b, w=0.1):
    sh = pcbnew.PCB_SHAPE(board); sh.SetShape(pcbnew.SHAPE_T_SEGMENT)
    sh.SetStart(pt(*a)); sh.SetEnd(pt(*b)); sh.SetLayer(layer); sh.SetWidth(mm(w)); board.Add(sh)
def arc(layer, c, start, angle, w=0.1):
    sh = pcbnew.PCB_SHAPE(board); sh.SetShape(pcbnew.SHAPE_T_ARC)
    sh.SetCenter(pt(*c)); sh.SetStart(pt(*start)); sh.SetArcAngleAndEnd(pcbnew.EDA_ANGLE(angle, pcbnew.DEGREES_T))
    sh.SetLayer(layer); sh.SetWidth(mm(w)); board.Add(sh)
E = pcbnew.Edge_Cuts
seg(E, (R, 0), (W - R, 0)); seg(E, (W, R), (W, H - R)); seg(E, (W - R, H), (R, H)); seg(E, (0, H - R), (0, R))
arc(E, (W - R, R), (W - R, 0), 90); arc(E, (W - R, H - R), (W, H - R), 90)
arc(E, (R, H - R), (R, H), 90);     arc(E, (R, R), (0, R), 90)

# ------------------------------------------------------------ silkscreen
def rect(layer, x0, y0, x1, y1, w=0.15):
    seg(layer, (x0, y0), (x1, y0), w); seg(layer, (x1, y0), (x1, y1), w)
    seg(layer, (x1, y1), (x0, y1), w); seg(layer, (x0, y1), (x0, y0), w)
def text(s, x, y, size=1.2, layer=pcbnew.F_SilkS):
    t = pcbnew.PCB_TEXT(board); t.SetText(s); t.SetPosition(pt(x, y)); t.SetLayer(layer)
    t.SetTextSize(pcbnew.VECTOR2I(mm(size), mm(size))); t.SetTextThickness(mm(size * 0.15)); board.Add(t)

rect(pcbnew.F_SilkS, 8.6, 4.2, 34.6, 74.2)            # Tang Nano 9K outline (est.)
text("TANG NANO 9K", 21.6, 40.0, 1.5)
text("USB-C", 21.6, 6.5, 1.0)
rect(pcbnew.F_SilkS, 42.0, 8.0, 76.0, 64.0)           # 1.8" TFT module outline (est.)
text("1.8in ST7735 TFT", 59.0, 36.0, 1.5)
labels = ["7", "8", "9", "/", "4", "5", "6", "x", "1", "2", "3", "-", "C", "0", "=", "+"]
for r in range(4):
    for c in range(4):
        text(labels[r * 4 + c], KX[c], KY[r], 3.0)
text("PG-16 CALC  v1.0", 59.0, 66.8, 1.3)
text("Designed by Pavan-G", 21.6, 77.0, 1.2)
text("BATT", 4.0, 80.5, 1.0); text("PWR", 84.0, 71.5, 1.0)

# ------------------------------------------------------------ net classes
nc_power = pcbnew.NETCLASS("Power")
nc_power.SetTrackWidth(mm(0.9)); nc_power.SetClearance(mm(0.25))
nc_power.SetViaDiameter(mm(0.8)); nc_power.SetViaDrill(mm(0.4))
ns = ds.m_NetSettings
ns.m_NetClasses["Power"] = nc_power
dflt = ns.m_DefaultNetClass
dflt.SetTrackWidth(mm(0.3)); dflt.SetClearance(mm(0.25))
dflt.SetViaDiameter(mm(0.6)); dflt.SetViaDrill(mm(0.3))
power_nets = [n for n in nets if re.search(r"(\+5V|\+3V3|VBAT|BOOST|VBUS|5V)", n, re.I)]
for n in power_nets:
    ns.m_NetClassPatternAssignments.push_back(pcbnew.NETCLASS_PATTERN(n, "Power")) if hasattr(pcbnew, "NETCLASS_PATTERN") else None
    netinfo[n].SetNetClass(nc_power)

# ------------------------------------------------------------ GND pours
gnd = netinfo.get("GND")
if gnd is not None and not os.environ.get("NO_ZONES"):   # route.py builds without pours
    for layer in (pcbnew.F_Cu, pcbnew.B_Cu):
        z = pcbnew.ZONE(board)
        z.SetLayer(layer); z.SetNet(gnd)
        z.SetLocalClearance(mm(0.3)); z.SetMinThickness(mm(0.25))
        z.SetPadConnection(pcbnew.ZONE_CONNECTION_THERMAL)
        ol = z.Outline(); ol.NewOutline()
        for (x, y) in [(0.5, 0.5), (89.5, 0.5), (89.5, 149.5), (0.5, 149.5)]:
            ol.Append(mm(OX + x), mm(OY + y))
        board.Add(z)

board.Save(OUT)
print(f"saved {OUT}: {len(comps)} footprints, {len(nets)} nets, power nets: {power_nets}")

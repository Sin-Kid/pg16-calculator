#!/usr/bin/env python3
"""Import a Freerouting .ses session (wires + vias) into pg16_calc.kicad_pcb.
KiCad 7's ImportSpecctraSES() only works inside the GUI, so this parses the
session file directly. SES units: 'resolution um 10' = 0.1 um; y is mirrored."""
import os, re, sys
import pcbnew

HERE = os.path.dirname(os.path.abspath(__file__))
PCB = os.path.join(HERE, "pg16_calc.kicad_pcb")
SES = os.path.join(HERE, "pg16_calc.ses")

text = open(SES).read()
res = re.search(r"\(resolution um (\d+)\)", text)
NM_PER_UNIT = 1000 // int(res.group(1)) if res else 100      # um/10 -> 100 nm

def to_pt(x, y):
    return pcbnew.VECTOR2I(int(float(x) * NM_PER_UNIT), int(-float(y) * NM_PER_UNIT))

def tokenize(s):
    return re.findall(r'\(|\)|"[^"]*"|[^\s()]+', s)

def parse(tokens):
    stack, cur = [], []
    for t in tokens:
        if t == "(":
            stack.append(cur); cur = []
        elif t == ")":
            done = cur; cur = stack.pop(); cur.append(done)
        else:
            cur.append(t.strip('"'))
    return cur

tree = parse(tokenize(text))[0]
def find(node, key):
    return [c for c in node if isinstance(c, list) and c and c[0] == key]

board = pcbnew.LoadBoard(PCB)
for t in list(board.GetTracks()):          # replace any earlier routing
    board.Remove(t)
layers = {"F.Cu": pcbnew.F_Cu, "B.Cu": pcbnew.B_Cu}
nets = board.GetNetsByName()

n_wires = n_vias = 0
routes = find(tree, "routes")[0]
network = find(routes, "network_out")[0]
for net in find(network, "net"):
    name = net[1]
    ni = nets[name] if nets.has_key(name) else None
    for wire in find(net, "wire"):
        path = find(wire, "path")[0]
        layer, width, coords = path[1], int(path[2]) * NM_PER_UNIT, path[3:]
        pts = [to_pt(coords[i], coords[i + 1]) for i in range(0, len(coords) - 1, 2)]
        for a, b in zip(pts, pts[1:]):
            tr = pcbnew.PCB_TRACK(board)
            tr.SetStart(a); tr.SetEnd(b); tr.SetWidth(width)
            tr.SetLayer(layers[layer])
            if ni: tr.SetNet(ni)
            board.Add(tr); n_wires += 1
    for via in find(net, "via"):
        m = re.search(r"_(\d+):(\d+)_um", via[1])
        dia, drill = (int(m.group(1)), int(m.group(2))) if m else (600, 300)
        v = pcbnew.PCB_VIA(board)
        v.SetPosition(to_pt(via[2], via[3]))
        v.SetWidth(pcbnew.FromMM(dia / 1000)); v.SetDrill(pcbnew.FromMM(drill / 1000))
        v.SetLayerPair(pcbnew.F_Cu, pcbnew.B_Cu)
        if ni: v.SetNet(ni)
        board.Add(v); n_vias += 1

pcbnew.ZONE_FILLER(board).Fill(board.Zones())
board.Save(PCB)
board = pcbnew.LoadBoard(PCB)
print(f"imported {n_wires} track segments, {n_vias} vias; "
      f"unrouted connections: {board.GetConnectivity().GetUnconnectedCount(True)}")
pcbnew.WriteDRCReport(board, os.path.join(HERE, "drc.rpt"), pcbnew.EDA_UNITS_MILLIMETRES, True)

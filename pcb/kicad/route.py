#!/usr/bin/env python3
"""Autoroute pg16_calc.kicad_pcb with Freerouting, then fill zones and run DRC.
Usage: python3 route.py <freerouting.jar>"""
import os, subprocess, sys
import pcbnew

HERE = os.path.dirname(os.path.abspath(__file__))
PCB = os.path.join(HERE, "pg16_calc.kicad_pcb")
DSN = os.path.join(HERE, "pg16_calc.dsn")
SES = os.path.join(HERE, "pg16_calc.ses")
JAR = sys.argv[1] if len(sys.argv) > 1 else "/tmp/fr.jar"

# rebuild the placed board without GND pours so Freerouting routes every
# GND pad with real tracks (with planes it assumes the pour connects them)
subprocess.run([sys.executable, os.path.join(HERE, "build_board.py")], check=True,
               env=dict(os.environ, NO_ZONES="1"))
board = pcbnew.LoadBoard(PCB)
if not pcbnew.ExportSpecctraDSN(board, DSN):
    sys.exit("DSN export failed")

# headless Freerouting: -de input, -do output, -mp max passes
subprocess.run(["xvfb-run", "-a", "java", "-jar", JAR,
                "-de", DSN, "-do", SES, "-mp", "40"], check=True, timeout=1800)

# KiCad 7's ImportSpecctraSES() needs the GUI, so parse the session ourselves
subprocess.run([sys.executable, os.path.join(HERE, "import_ses.py")], check=True)

# put the GND pours back on both layers, fill, and check
board = pcbnew.LoadBoard(PCB)
gnd = board.FindNet("GND")
OX = OY = 50.0
for layer in (pcbnew.F_Cu, pcbnew.B_Cu):
    z = pcbnew.ZONE(board)
    z.SetLayer(layer); z.SetNet(gnd)
    z.SetLocalClearance(pcbnew.FromMM(0.3)); z.SetMinThickness(pcbnew.FromMM(0.25))
    z.SetPadConnection(pcbnew.ZONE_CONNECTION_THERMAL)
    ol = z.Outline(); ol.NewOutline()
    for (x, y) in [(0.5, 0.5), (89.5, 0.5), (89.5, 149.5), (0.5, 149.5)]:
        ol.Append(pcbnew.FromMM(OX + x), pcbnew.FromMM(OY + y))
    board.Add(z)
pcbnew.ZONE_FILLER(board).Fill(board.Zones())
board.Save(PCB)
board = pcbnew.LoadBoard(PCB)
print("after pours: unrouted connections:", board.GetConnectivity().GetUnconnectedCount(True))
pcbnew.WriteDRCReport(board, os.path.join(HERE, "drc.rpt"), pcbnew.EDA_UNITS_MILLIMETRES, True)

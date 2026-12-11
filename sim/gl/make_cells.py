#!/usr/bin/env python3
"""Make cells_sim_noblack.v from the installed Yosys Gowin simulation library.

Yosys 0.71's share/gowin/cells_sim.v has two problems for gate-level simulation:
  * SPX9 is an empty black box (our spx9_model.v replaces it; DPX9B lives in cells_xtra).
  * IOBUF has `assign I = IO;` instead of `assign O = IO;`, which drives the buffer's input.
This script copies the library, removes the SPX9 stub and fixes the IOBUF line.
"""
import os, re, sys
import yowasp_yosys
src = os.path.join(os.path.dirname(yowasp_yosys.__file__), "share", "gowin", "cells_sim.v")
s = open(src).read()
s = re.sub(r"\nmodule SPX9 \(.*?\nendmodule", "\n// SPX9 stub removed: see spx9_model.v", s, flags=re.S)
s = s.replace("  assign I = IO;", "  assign O = IO;   // PATCHED (was: assign I = IO;)")
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "cells_sim_noblack.v")
open(out, "w").write(s)
print("wrote", out)

#!/usr/bin/env bash
# Synthesize the Tang Nano 9K top with shortened delays (SIM_DIV=1000) and write a
# gate-level Verilog netlist for sim/tb_gl.sv.  Needs: pip install yowasp-yosys
set -euo pipefail
cd "$(dirname "$0")"
R=$(cd ../.. && pwd)
cp "$R/sw/calc.hex" prog.hex            # default-parameter files read during elaboration
cp "$R/rtl/periph/font8x8.hex" font8x8.hex
yowasp-yosys -q -p "
  read_verilog -sv $R/rtl/board/tangnano9k_top.sv $R/rtl/soc/*.sv $R/rtl/core/*.sv $R/rtl/periph/*.sv;
  chparam -set PROG \"$R/sw/calc.hex\" -set FONT_FILE \"$R/rtl/periph/font8x8.hex\" -set SIM_DIV 1000 tangnano9k_top;
  synth_gowin -top tangnano9k_top;
  write_verilog -noattr gl_netlist.v"
python3 make_cells.py
echo "wrote $(pwd)/gl_netlist.v"

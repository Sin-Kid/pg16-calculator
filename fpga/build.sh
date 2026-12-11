#!/usr/bin/env bash
# Build the PG-16 calculator bitstream for the Sipeed Tang Nano 9K
# with the open-source flow: Yosys -> nextpnr-himbaechel (Gowin) -> gowin_pack.
#
# One-time setup:
#   pip install yowasp-yosys yowasp-nextpnr-himbaechel-gowin apycula
# Flash (SRAM, lost on power-off):   openFPGALoader -b tangnano9k build/pg16_calc.fs
# Flash (permanent, on-board flash): openFPGALoader -b tangnano9k -f build/pg16_calc.fs
# (or use Gowin Programmer on Windows)
set -euo pipefail
cd "$(dirname "$0")"
R=$(cd .. && pwd)
mkdir -p build && cd build

# 1. firmware
python3 "$R/sw/asm.py" "$R/sw/calc.s" -o "$R/sw/calc.hex" -l "$R/sw/calc.lst" --pad 1024

# 2. synthesis
yowasp-yosys -q -p "
  read_verilog -sv $R/rtl/board/tangnano9k_top.sv $R/rtl/soc/*.sv $R/rtl/core/*.sv $R/rtl/periph/*.sv;
  chparam -set PROG \"$R/sw/calc.hex\" -set FONT_FILE \"$R/rtl/periph/font8x8.hex\" tangnano9k_top;
  synth_gowin -top tangnano9k_top -json pg16_calc.json;
  tee -q -o stat.txt stat"

# 3. place & route (27 MHz target)
yowasp-nextpnr-himbaechel-gowin --json pg16_calc.json --write pnr.json \
  --device GW1NR-LV9QN88PC6/I5 --vopt family=GW1N-9C --vopt cst=../tangnano9k.cst \
  --freq 27 2>&1 | tee pnr.log | grep -E "LUT4:|DFF:|BSRAM:|Max frequency"

# 4. bitstream
gowin_pack -d GW1N-9C -o pg16_calc.fs pnr.json
echo "Bitstream: $(pwd)/pg16_calc.fs"

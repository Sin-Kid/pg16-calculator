# Gate-level simulation of the synthesized netlist

`gl_netlist.v` is the Tang Nano 9K design after `yowasp-yosys synth_gowin`, built with
`SIM_DIV=1000` (shortened keypad/LCD delays) so it simulates in about 4 minutes:

    cd sim && make gl        # runs gl/build_netlist.sh, then the testbench (~4 min)


Cell library notes (problems in the Yosys 0.71 Gowin simulation library, not in this design):
- `SPX9` and `DPX9B` (block RAMs) are black-box stubs, so `spx9_model.v` and `dpx9b_model.v`
  are behavioural models written from Gowin UG285 (SPX9 loads its INIT_RAM contents).
- The `IOBUF` model has `assign I = IO;` instead of `assign O = IO;`, which drives the
  buffer's input net. `make_cells.py` writes `cells_sim_noblack.v`: the installed library with that line fixed
  and the SPX9 stub removed.
Zero-delay functional simulation only: timing is checked by nextpnr, not here.

# sim/Makefile -- PG-16 simulation targets (run from sim/)
IVERILOG ?= iverilog
IVFLAGS  ?= -g2012 -Wall
VVP      ?= vvp
PYTHON   ?= python3

CORE_RTL := $(wildcard ../rtl/core/*.sv)

.PHONY: core alu core-all clean-core

# Full single-cycle core test: generate program, build, run, fail on errors
core: core_test.hex
	$(IVERILOG) $(IVFLAGS) -o tb_cpu_core.vvp $(CORE_RTL) tb_cpu_core.sv
	$(VVP) -n tb_cpu_core.vvp | tee tb_cpu_core.log
	@grep -q "ALL TESTS PASSED" tb_cpu_core.log

core_test.hex core_expected.hex core_meta.hex: gen_core_test.py
	$(PYTHON) gen_core_test.py

# Randomised ALU test vs behavioural model
alu:
	$(IVERILOG) $(IVFLAGS) -o tb_alu.vvp ../rtl/core/alu.sv tb_alu.sv
	$(VVP) -n tb_alu.vvp | tee tb_alu.log
	@grep -q "ALL TESTS PASSED" tb_alu.log

core-all: alu core

clean-core:
	rm -f tb_cpu_core.vvp tb_alu.vvp tb_cpu_core.log tb_alu.log \
	      core_test.hex core_expected.hex core_meta.hex

# ---------------------------------------------------------------------------
# Peripherals (rtl/periph): uart_tx, keypad_scanner, font_rom, spi_master,
# st7735_text_ctrl.  `make periph` builds + runs all peripheral testbenches
# and fails if any of them does not print "ALL TESTS PASSED".
# `make periph-synth` runs the yosys generic synthesis check on each module.
# ---------------------------------------------------------------------------
PERIPH_DIR  := ../rtl/periph
FONT_HEX    := $(PERIPH_DIR)/font8x8.hex
PERIPH_TBS  := uart_tx keypad_scanner font_rom spi_master st7735_text_ctrl
PERIPH_RTL_uart_tx          := $(PERIPH_DIR)/uart_tx.sv
PERIPH_RTL_keypad_scanner   := $(PERIPH_DIR)/keypad_scanner.sv
PERIPH_RTL_font_rom         := $(PERIPH_DIR)/font_rom.sv
PERIPH_RTL_spi_master       := $(PERIPH_DIR)/spi_master.sv
PERIPH_RTL_st7735_text_ctrl := $(PERIPH_DIR)/st7735_text_ctrl.sv \
                               $(PERIPH_DIR)/spi_master.sv $(PERIPH_DIR)/font_rom.sv

.PHONY: periph periph-synth clean-periph $(addprefix periph-,$(PERIPH_TBS))

periph: $(addprefix periph-,$(PERIPH_TBS))
	@echo "=== periph: all peripheral testbenches passed ==="

$(FONT_HEX): $(PERIPH_DIR)/gen_font.py
	$(PYTHON) $(PERIPH_DIR)/gen_font.py $(FONT_HEX)

# periph-<module>: build tb_<module>.sv against its RTL, run, check the log
# (st7735 also writes frame.ppm - the rendered 128x160 screen)
$(addprefix periph-,$(PERIPH_TBS)): periph-%: $(FONT_HEX)
	$(IVERILOG) $(IVFLAGS) -o tb_$*.vvp $(PERIPH_RTL_$*) tb_$*.sv
	$(VVP) -n tb_$*.vvp | tee tb_$*.log
	@grep -q "ALL TESTS PASSED" tb_$*.log

# yosys generic synthesis of every peripheral (run in rtl/periph so that
# $readmemh finds font8x8.hex); cell counts end up in synth_<module>.log
periph-synth: $(FONT_HEX)
	@for m in $(PERIPH_TBS); do \
	  files=$$(echo "$(PERIPH_RTL_st7735_text_ctrl)" | tr ' ' '\n' | sed 's|.*/||' | tr '\n' ' '); \
	  [ $$m = st7735_text_ctrl ] || files=$$m.sv; \
	  (cd $(PERIPH_DIR) && yosys -p "read_verilog -sv $$files; synth -top $$m; stat" ) \
	     > synth_$$m.log 2>&1 || { echo "yosys FAILED for $$m (see sim/synth_$$m.log)"; exit 1; }; \
	  printf "%-18s %s\n" $$m "$$(grep 'Number of cells' synth_$$m.log | tail -1 | sed 's/ *Number of cells: *//') cells (generic synth, whole hierarchy)"; \
	done

clean-periph:
	rm -f $(addprefix tb_,$(addsuffix .vvp,$(PERIPH_TBS))) \
	      $(addprefix tb_,$(addsuffix .log,$(PERIPH_TBS))) \
	      $(addprefix synth_,$(addsuffix .log,$(PERIPH_TBS))) frame.ppm

# ---------------- full system (CPU + firmware + peripherals) ----------------
SOC_SRC = tb_soc.sv ../rtl/soc/*.sv ../rtl/core/*.sv ../rtl/periph/*.sv
.PHONY: soc
soc: ../sw/calc.hex
	iverilog -g2012 -o soc.vvp -s tb_soc $(SOC_SRC)
	vvp -n soc.vvp | tee soc.log
	@grep -q "ALL TESTS PASSED" soc.log

# ---------------- random differential test: RTL core vs sw/iss.py ----------------
.PHONY: diff
diff:
	iverilog -g2012 -o diff.vvp -s tb_diff tb_diff.sv ../rtl/core/*.sv
	cd diff && python3 gen_diff.py 300

# ---------------- gate-level test of the synthesized Tang Nano netlist ----------------
# Netlist: yowasp-yosys synth_gowin with SIM_DIV=1000 -> gl/gl_netlist.v (see gl/README.md)
GL_LIB = gl/dpx9b_model.v gl/spx9_model.v gl/cells_sim_noblack.v
.PHONY: gl
gl:
	./gl/build_netlist.sh
	iverilog -g2012 -o gl.vvp -s tb_gl tb_gl.sv gl/gl_netlist.v $(GL_LIB)
	vvp -n gl.vvp | tee gl/gl_run.log
	@grep -q "GATE-LEVEL PASSED" gl/gl_run.log

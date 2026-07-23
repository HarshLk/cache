SHELL := /bin/bash

TOP ?= tb_smoke
TEST ?= tb/tests/$(TOP).sv
SEED ?= 1
WAVE ?= build/$(TOP).vcd

.DEFAULT_GOAL := help

.PHONY: help tools sim wave list clean

help:
	@printf '%s\n' \
		"Cache controller development targets:" \
		"  make tools                         Check Icarus, vvp, and GTKWave" \
		"  make sim TOP=<top> TEST=<file>     Compile and run one test" \
		"  make wave WAVE=<file.vcd>          Open a generated waveform" \
		"  make list                          List current RTL and testbench sources" \
		"  make clean                         Remove generated outputs" \
		"" \
		"Optional simulation variables:" \
		"  SEED=<integer>                     Reproducible random seed (default: 1)" \
		"  WAVE=<path.vcd>                    VCD output path"

tools:
	@./scripts/check_tools.sh

sim: tools
	@TOP="$(TOP)" TEST="$(TEST)" SEED="$(SEED)" WAVE="$(WAVE)" \
		./scripts/run_sim.sh

wave:
	@test -f "$(WAVE)" || { \
		printf 'Waveform not found: %s\n' "$(WAVE)" >&2; \
		exit 2; \
	}
	@gtkwave "$(WAVE)"

list:
	@find rtl tb -type f \( -name '*.v' -o -name '*.sv' \) -print | sort

clean:
	@find build -mindepth 1 -maxdepth 1 ! -name '.gitkeep' -delete
	@find reports -mindepth 1 -maxdepth 1 ! -name '.gitkeep' -delete


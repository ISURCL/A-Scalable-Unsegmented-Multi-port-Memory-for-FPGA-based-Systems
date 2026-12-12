# Unified build, verification, benchmark, and synthesis Makefile (SystemVerilog / Verilator)

PORTS          ?= 4
WIDTH          ?= 64
FRAGMENT_DEPTH ?= 512
REORDER_DEPTH  ?= 64
FIFO_DEPTH     ?= 64
FC_FIFO_DEPTH  ?= 32
BENCH_CYCLES   ?= 10000
TOP            ?= omega_multi_port_memory
PART           ?= xc7a200tfbg676-2
CLK_PERIOD     ?= 4.000

BUILD_DIR := build

RTL_COMMON := rtl/simple_ram.sv rtl/reorder_queue.sv
RTL_OMEGA  := $(RTL_COMMON) rtl/basic_switch_ff.sv rtl/omega_network_ff.sv rtl/linked_list_fifo.sv rtl/omega_multi_port_memory.sv
RTL_FC     := $(RTL_COMMON) rtl/std_fifo.sv rtl/arbiter.sv rtl/cross_bar.sv rtl/fully_connected_multi_port_memory.sv

VERILATOR_LINT_FLAGS := --lint-only -Wall -Irtl
VERILATOR_SIM_FLAGS  := --binary --timing -Wall -j 0 -Wno-fatal -Irtl

.PHONY: all lint unit test test-omega test-fc test-matrix bench bench-omega bench-fc synth-yosys synth-vivado paper clean

all: lint unit test

$(BUILD_DIR):
	@mkdir -p $(BUILD_DIR)

lint:
	@echo "==> Linting omega_multi_port_memory (WIDTH=64, PORTS=8)"
	verilator $(VERILATOR_LINT_FLAGS) --top-module omega_multi_port_memory $(RTL_OMEGA)
	@echo "==> Linting omega_multi_port_memory (WIDTH=8, PORTS=4)"
	verilator $(VERILATOR_LINT_FLAGS) -GWIDTH=8 -GPORTS=4 --top-module omega_multi_port_memory $(RTL_OMEGA)
	@echo "==> Linting fully_connected_multi_port_memory (WIDTH=64, PORTS=8)"
	verilator $(VERILATOR_LINT_FLAGS) --top-module fully_connected_multi_port_memory $(RTL_FC)
	@echo "==> Linting fully_connected_multi_port_memory (WIDTH=8, PORTS=4)"
	verilator $(VERILATOR_LINT_FLAGS) -GWIDTH=8 -GPORTS=4 --top-module fully_connected_multi_port_memory $(RTL_FC)

define run_unit
	@echo "==> Unit test: $(1)"
	verilator $(VERILATOR_SIM_FLAGS) $(3) --Mdir $(BUILD_DIR)/unit_$(1) --top-module $(1) $(2) tb/unit/$(1).sv
	./$(BUILD_DIR)/unit_$(1)/V$(1)
endef

unit: $(BUILD_DIR)
	$(call run_unit,std_fifo_tb,rtl/std_fifo.sv,)
	$(call run_unit,arbiter_tb,rtl/std_fifo.sv rtl/arbiter.sv,)
	$(call run_unit,cross_bar_tb,rtl/std_fifo.sv rtl/arbiter.sv rtl/cross_bar.sv,)
	$(call run_unit,reorder_queue_tb,rtl/reorder_queue.sv,)
	$(call run_unit,omega_network_ff_tb,rtl/basic_switch_ff.sv rtl/omega_network_ff.sv,)
	$(call run_unit,linked_list_fifo_tb,rtl/linked_list_fifo.sv,-Wno-UNOPTFLAT)

test-omega: $(BUILD_DIR)
	@echo "==> Functional test: omega_multi_port_memory (PORTS=$(PORTS), WIDTH=$(WIDTH), FRAGMENT_DEPTH=$(FRAGMENT_DEPTH), REORDER_DEPTH=$(REORDER_DEPTH), FIFO_DEPTH=$(FIFO_DEPTH))"
	verilator $(VERILATOR_SIM_FLAGS) --Mdir $(BUILD_DIR)/test_omega \
		-GPORTS=$(PORTS) -GWIDTH=$(WIDTH) -GFRAGMENT_DEPTH=$(FRAGMENT_DEPTH) \
		-GREORDER_DEPTH=$(REORDER_DEPTH) -GFIFO_DEPTH=$(FIFO_DEPTH) \
		--top-module multi_port_memory_tb $(RTL_OMEGA) tb/multi_port_memory_gold.sv tb/multi_port_memory_tb.sv
	./$(BUILD_DIR)/test_omega/Vmulti_port_memory_tb

test-fc: $(BUILD_DIR)
	@echo "==> Functional test: fully_connected_multi_port_memory (PORTS=$(PORTS), WIDTH=$(WIDTH), FRAGMENT_DEPTH=$(FRAGMENT_DEPTH), REORDER_DEPTH=$(REORDER_DEPTH), FIFO_DEPTH=$(FC_FIFO_DEPTH))"
	verilator $(VERILATOR_SIM_FLAGS) --Mdir $(BUILD_DIR)/test_fc -DUSE_FULLY_CONNECTED \
		-GPORTS=$(PORTS) -GWIDTH=$(WIDTH) -GFRAGMENT_DEPTH=$(FRAGMENT_DEPTH) \
		-GREORDER_DEPTH=$(REORDER_DEPTH) -GFIFO_DEPTH=$(FC_FIFO_DEPTH) \
		--top-module multi_port_memory_tb $(RTL_FC) tb/multi_port_memory_gold.sv tb/multi_port_memory_tb.sv
	./$(BUILD_DIR)/test_fc/Vmulti_port_memory_tb

test: test-omega test-fc

test-matrix:
	@$(MAKE) test PORTS=4  WIDTH=8  FRAGMENT_DEPTH=256 REORDER_DEPTH=32 FIFO_DEPTH=32 FC_FIFO_DEPTH=32
	@$(MAKE) test PORTS=4  WIDTH=64 FRAGMENT_DEPTH=512 REORDER_DEPTH=64 FIFO_DEPTH=64 FC_FIFO_DEPTH=32
	@$(MAKE) test PORTS=8  WIDTH=64 FRAGMENT_DEPTH=512 REORDER_DEPTH=64 FIFO_DEPTH=64 FC_FIFO_DEPTH=32
	@$(MAKE) test PORTS=16 WIDTH=32 FRAGMENT_DEPTH=256 REORDER_DEPTH=32 FIFO_DEPTH=32 FC_FIFO_DEPTH=32

bench-omega: $(BUILD_DIR)
	@echo "==> Benchmark: omega_multi_port_memory (PORTS=$(PORTS), WIDTH=$(WIDTH), REORDER_DEPTH=$(REORDER_DEPTH), FIFO_DEPTH=$(FIFO_DEPTH))"
	verilator $(VERILATOR_SIM_FLAGS) --Mdir $(BUILD_DIR)/bench_omega \
		-GPORTS=$(PORTS) -GWIDTH=$(WIDTH) -GFRAGMENT_DEPTH=$(FRAGMENT_DEPTH) \
		-GREORDER_DEPTH=$(REORDER_DEPTH) -GFIFO_DEPTH=$(FIFO_DEPTH) -GBENCH_CYCLES=$(BENCH_CYCLES) \
		--top-module multi_port_memory_bench $(RTL_OMEGA) tb/multi_port_memory_gold.sv tb/multi_port_memory_bench.sv
	./$(BUILD_DIR)/bench_omega/Vmulti_port_memory_bench

bench-fc: $(BUILD_DIR)
	@echo "==> Benchmark: fully_connected_multi_port_memory (PORTS=$(PORTS), WIDTH=$(WIDTH), REORDER_DEPTH=$(REORDER_DEPTH), FIFO_DEPTH=$(FC_FIFO_DEPTH))"
	verilator $(VERILATOR_SIM_FLAGS) --Mdir $(BUILD_DIR)/bench_fc -DUSE_FULLY_CONNECTED \
		-GPORTS=$(PORTS) -GWIDTH=$(WIDTH) -GFRAGMENT_DEPTH=$(FRAGMENT_DEPTH) \
		-GREORDER_DEPTH=$(REORDER_DEPTH) -GFIFO_DEPTH=$(FC_FIFO_DEPTH) -GBENCH_CYCLES=$(BENCH_CYCLES) \
		--top-module multi_port_memory_bench $(RTL_FC) tb/multi_port_memory_gold.sv tb/multi_port_memory_bench.sv
	./$(BUILD_DIR)/bench_fc/Vmulti_port_memory_bench

bench: bench-omega bench-fc

synth-yosys:
	@echo "==> Yosys synthesis check: omega_multi_port_memory"
	yosys -q -s synth/yosys.ys
	@echo "==> Yosys synthesis check: fully_connected_multi_port_memory"
	yosys -q -p "read_verilog -sv -DSYNTHESIS rtl/simple_ram.sv rtl/reorder_queue.sv rtl/std_fifo.sv rtl/arbiter.sv rtl/cross_bar.sv rtl/fully_connected_multi_port_memory.sv; chparam -set PORTS $(PORTS) -set WIDTH $(WIDTH) -set FRAGMENT_DEPTH $(FRAGMENT_DEPTH) -set REORDER_DEPTH $(REORDER_DEPTH) -set FIFO_DEPTH $(FC_FIFO_DEPTH) fully_connected_multi_port_memory; hierarchy -check -top fully_connected_multi_port_memory; proc; opt; check -assert; stat"

synth-vivado:
	@echo "==> Vivado out-of-context synthesis: $(TOP) (PORTS=$(PORTS), PART=$(PART))"
	vivado -mode batch -nojournal -nolog -source synth/vivado.tcl -tclargs \
		$(TOP) $(PART) $(PORTS) $(WIDTH) $(FRAGMENT_DEPTH) $(REORDER_DEPTH) $(if $(filter omega_multi_port_memory,$(TOP)),$(FIFO_DEPTH),$(FC_FIFO_DEPTH)) $(BUILD_DIR)/vivado_$(TOP)

paper:
	@echo "==> Building paper PDF in docs/paper"
	$(MAKE) -C docs/paper

clean:
	rm -rf $(BUILD_DIR) obj_dir vivado *.vcd *.vvp *.csv *.jou *.log *.str .Xil work transcript
	$(MAKE) -C docs/paper clean

# Unified build, verification, benchmark, and synthesis Makefile

SIM            ?= verilator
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

RTL_COMMON := rtl/simple_ram.v rtl/reorder_queue.v
RTL_OMEGA  := $(RTL_COMMON) rtl/basic_switch_ff.v rtl/omega_network_ff.v rtl/linked_list_fifo.v rtl/omega_multi_port_memory.v
RTL_FC     := $(RTL_COMMON) rtl/std_fifo.v rtl/arbiter.v rtl/cross_bar.v rtl/fully_connected_multi_port_memory.v
RTL_ALL    := $(sort $(RTL_OMEGA) $(RTL_FC))

VERILATOR_LINT_FLAGS := --lint-only -Wall -Irtl
VERILATOR_SIM_FLAGS  := --binary --timing -j 0 -Wno-fatal -Irtl
IVERILOG_FLAGS       := -g2005 -Irtl

.PHONY: all lint unit test test-omega test-fc test-matrix bench bench-omega bench-fc synth-yosys synth-vivado clean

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

define run_unit_verilator
	@echo "==> Unit test (verilator): $(1)"
	verilator $(VERILATOR_SIM_FLAGS) --Mdir $(BUILD_DIR)/unit_$(1) --top-module $(1) $(2) tb/unit/$(1).v
	./$(BUILD_DIR)/unit_$(1)/V$(1)
endef

define run_unit_iverilog
	@echo "==> Unit test (iverilog): $(1)"
	iverilog $(IVERILOG_FLAGS) -s $(1) -o $(BUILD_DIR)/unit_$(1).vvp $(2) tb/unit/$(1).v
	vvp $(BUILD_DIR)/unit_$(1).vvp
endef

unit: $(BUILD_DIR)
ifeq ($(SIM),verilator)
	$(call run_unit_verilator,std_fifo_tb,rtl/std_fifo.v)
	$(call run_unit_verilator,arbiter_tb,rtl/std_fifo.v rtl/arbiter.v)
	$(call run_unit_verilator,cross_bar_tb,rtl/std_fifo.v rtl/arbiter.v rtl/cross_bar.v)
	$(call run_unit_verilator,reorder_queue_tb,rtl/reorder_queue.v)
	$(call run_unit_verilator,omega_network_ff_tb,rtl/basic_switch_ff.v rtl/omega_network_ff.v)
	$(call run_unit_verilator,linked_list_fifo_tb,rtl/linked_list_fifo.v)
else
	$(call run_unit_iverilog,std_fifo_tb,rtl/std_fifo.v)
	$(call run_unit_iverilog,arbiter_tb,rtl/std_fifo.v rtl/arbiter.v)
	$(call run_unit_iverilog,cross_bar_tb,rtl/std_fifo.v rtl/arbiter.v rtl/cross_bar.v)
	$(call run_unit_iverilog,reorder_queue_tb,rtl/reorder_queue.v)
	$(call run_unit_iverilog,omega_network_ff_tb,rtl/basic_switch_ff.v rtl/omega_network_ff.v)
	$(call run_unit_iverilog,linked_list_fifo_tb,rtl/linked_list_fifo.v)
endif

test-omega: $(BUILD_DIR)
	@echo "==> Functional test: omega_multi_port_memory (PORTS=$(PORTS), WIDTH=$(WIDTH), FRAGMENT_DEPTH=$(FRAGMENT_DEPTH), REORDER_DEPTH=$(REORDER_DEPTH), FIFO_DEPTH=$(FIFO_DEPTH))"
ifeq ($(SIM),verilator)
	verilator $(VERILATOR_SIM_FLAGS) --Mdir $(BUILD_DIR)/test_omega \
		-GPORTS=$(PORTS) -GWIDTH=$(WIDTH) -GFRAGMENT_DEPTH=$(FRAGMENT_DEPTH) \
		-GREORDER_DEPTH=$(REORDER_DEPTH) -GFIFO_DEPTH=$(FIFO_DEPTH) \
		--top-module multi_port_memory_tb $(RTL_OMEGA) tb/multi_port_memory_gold.v tb/multi_port_memory_tb.v
	./$(BUILD_DIR)/test_omega/Vmulti_port_memory_tb
else
	iverilog $(IVERILOG_FLAGS) -s multi_port_memory_tb \
		-Pmulti_port_memory_tb.PORTS=$(PORTS) -Pmulti_port_memory_tb.WIDTH=$(WIDTH) \
		-Pmulti_port_memory_tb.FRAGMENT_DEPTH=$(FRAGMENT_DEPTH) \
		-Pmulti_port_memory_tb.REORDER_DEPTH=$(REORDER_DEPTH) -Pmulti_port_memory_tb.FIFO_DEPTH=$(FIFO_DEPTH) \
		-o $(BUILD_DIR)/test_omega.vvp $(RTL_OMEGA) tb/multi_port_memory_gold.v tb/multi_port_memory_tb.v
	vvp $(BUILD_DIR)/test_omega.vvp
endif

test-fc: $(BUILD_DIR)
	@echo "==> Functional test: fully_connected_multi_port_memory (PORTS=$(PORTS), WIDTH=$(WIDTH), FRAGMENT_DEPTH=$(FRAGMENT_DEPTH), REORDER_DEPTH=$(REORDER_DEPTH), FIFO_DEPTH=$(FC_FIFO_DEPTH))"
ifeq ($(SIM),verilator)
	verilator $(VERILATOR_SIM_FLAGS) --Mdir $(BUILD_DIR)/test_fc -DUSE_FULLY_CONNECTED \
		-GPORTS=$(PORTS) -GWIDTH=$(WIDTH) -GFRAGMENT_DEPTH=$(FRAGMENT_DEPTH) \
		-GREORDER_DEPTH=$(REORDER_DEPTH) -GFIFO_DEPTH=$(FC_FIFO_DEPTH) \
		--top-module multi_port_memory_tb $(RTL_FC) tb/multi_port_memory_gold.v tb/multi_port_memory_tb.v
	./$(BUILD_DIR)/test_fc/Vmulti_port_memory_tb
else
	iverilog $(IVERILOG_FLAGS) -s multi_port_memory_tb -DUSE_FULLY_CONNECTED \
		-Pmulti_port_memory_tb.PORTS=$(PORTS) -Pmulti_port_memory_tb.WIDTH=$(WIDTH) \
		-Pmulti_port_memory_tb.FRAGMENT_DEPTH=$(FRAGMENT_DEPTH) \
		-Pmulti_port_memory_tb.REORDER_DEPTH=$(REORDER_DEPTH) -Pmulti_port_memory_tb.FIFO_DEPTH=$(FC_FIFO_DEPTH) \
		-o $(BUILD_DIR)/test_fc.vvp $(RTL_FC) tb/multi_port_memory_gold.v tb/multi_port_memory_tb.v
	vvp $(BUILD_DIR)/test_fc.vvp
endif

test: test-omega test-fc

test-matrix:
	@$(MAKE) test PORTS=4  WIDTH=8  FRAGMENT_DEPTH=256 REORDER_DEPTH=32 FIFO_DEPTH=32 FC_FIFO_DEPTH=32
	@$(MAKE) test PORTS=4  WIDTH=64 FRAGMENT_DEPTH=512 REORDER_DEPTH=64 FIFO_DEPTH=64 FC_FIFO_DEPTH=32
	@$(MAKE) test PORTS=8  WIDTH=64 FRAGMENT_DEPTH=512 REORDER_DEPTH=64 FIFO_DEPTH=64 FC_FIFO_DEPTH=32
	@$(MAKE) test PORTS=16 WIDTH=32 FRAGMENT_DEPTH=256 REORDER_DEPTH=32 FIFO_DEPTH=32 FC_FIFO_DEPTH=32

bench-omega: $(BUILD_DIR)
	@echo "==> Benchmark: omega_multi_port_memory (PORTS=$(PORTS), WIDTH=$(WIDTH), REORDER_DEPTH=$(REORDER_DEPTH), FIFO_DEPTH=$(FIFO_DEPTH))"
ifeq ($(SIM),verilator)
	verilator $(VERILATOR_SIM_FLAGS) --Mdir $(BUILD_DIR)/bench_omega \
		-GPORTS=$(PORTS) -GWIDTH=$(WIDTH) -GFRAGMENT_DEPTH=$(FRAGMENT_DEPTH) \
		-GREORDER_DEPTH=$(REORDER_DEPTH) -GFIFO_DEPTH=$(FIFO_DEPTH) -GBENCH_CYCLES=$(BENCH_CYCLES) \
		--top-module multi_port_memory_bench $(RTL_OMEGA) tb/multi_port_memory_gold.v tb/multi_port_memory_bench.v
	./$(BUILD_DIR)/bench_omega/Vmulti_port_memory_bench
else
	iverilog $(IVERILOG_FLAGS) -s multi_port_memory_bench \
		-Pmulti_port_memory_bench.PORTS=$(PORTS) -Pmulti_port_memory_bench.WIDTH=$(WIDTH) \
		-Pmulti_port_memory_bench.FRAGMENT_DEPTH=$(FRAGMENT_DEPTH) \
		-Pmulti_port_memory_bench.REORDER_DEPTH=$(REORDER_DEPTH) -Pmulti_port_memory_bench.FIFO_DEPTH=$(FIFO_DEPTH) \
		-Pmulti_port_memory_bench.BENCH_CYCLES=$(BENCH_CYCLES) \
		-o $(BUILD_DIR)/bench_omega.vvp $(RTL_OMEGA) tb/multi_port_memory_gold.v tb/multi_port_memory_bench.v
	vvp $(BUILD_DIR)/bench_omega.vvp
endif

bench-fc: $(BUILD_DIR)
	@echo "==> Benchmark: fully_connected_multi_port_memory (PORTS=$(PORTS), WIDTH=$(WIDTH), REORDER_DEPTH=$(REORDER_DEPTH), FIFO_DEPTH=$(FC_FIFO_DEPTH))"
ifeq ($(SIM),verilator)
	verilator $(VERILATOR_SIM_FLAGS) --Mdir $(BUILD_DIR)/bench_fc -DUSE_FULLY_CONNECTED \
		-GPORTS=$(PORTS) -GWIDTH=$(WIDTH) -GFRAGMENT_DEPTH=$(FRAGMENT_DEPTH) \
		-GREORDER_DEPTH=$(REORDER_DEPTH) -GFIFO_DEPTH=$(FC_FIFO_DEPTH) -GBENCH_CYCLES=$(BENCH_CYCLES) \
		--top-module multi_port_memory_bench $(RTL_FC) tb/multi_port_memory_gold.v tb/multi_port_memory_bench.v
	./$(BUILD_DIR)/bench_fc/Vmulti_port_memory_bench
else
	iverilog $(IVERILOG_FLAGS) -s multi_port_memory_bench -DUSE_FULLY_CONNECTED \
		-Pmulti_port_memory_bench.PORTS=$(PORTS) -Pmulti_port_memory_bench.WIDTH=$(WIDTH) \
		-Pmulti_port_memory_bench.FRAGMENT_DEPTH=$(FRAGMENT_DEPTH) \
		-Pmulti_port_memory_bench.REORDER_DEPTH=$(REORDER_DEPTH) -Pmulti_port_memory_bench.FIFO_DEPTH=$(FC_FIFO_DEPTH) \
		-Pmulti_port_memory_bench.BENCH_CYCLES=$(BENCH_CYCLES) \
		-o $(BUILD_DIR)/bench_fc.vvp $(RTL_FC) tb/multi_port_memory_gold.v tb/multi_port_memory_bench.v
	vvp $(BUILD_DIR)/bench_fc.vvp
endif

bench: bench-omega bench-fc

synth-yosys:
	@echo "==> Yosys synthesis check: omega_multi_port_memory"
	yosys -q -s synth/yosys.ys
	@echo "==> Yosys synthesis check: fully_connected_multi_port_memory"
	yosys -q -p "read_verilog -DSYNTHESIS rtl/simple_ram.v rtl/reorder_queue.v rtl/std_fifo.v rtl/arbiter.v rtl/cross_bar.v rtl/fully_connected_multi_port_memory.v; chparam -set PORTS $(PORTS) -set WIDTH $(WIDTH) -set FRAGMENT_DEPTH $(FRAGMENT_DEPTH) -set REORDER_DEPTH $(REORDER_DEPTH) -set FIFO_DEPTH $(FC_FIFO_DEPTH) fully_connected_multi_port_memory; hierarchy -check -top fully_connected_multi_port_memory; proc; opt; check -assert; stat"

synth-vivado:
	@echo "==> Vivado out-of-context synthesis: $(TOP) (PORTS=$(PORTS), PART=$(PART))"
	vivado -mode batch -nojournal -nolog -source synth/vivado.tcl -tclargs \
		$(TOP) $(PART) $(PORTS) $(WIDTH) $(FRAGMENT_DEPTH) $(REORDER_DEPTH) $(if $(filter omega_multi_port_memory,$(TOP)),$(FIFO_DEPTH),$(FC_FIFO_DEPTH)) $(BUILD_DIR)/vivado_$(TOP)

clean:
	rm -rf $(BUILD_DIR) obj_dir vivado *.vcd *.vvp *.csv *.jou *.log *.str .Xil work transcript

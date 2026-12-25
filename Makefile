# =============================================================================
# Makefile - MTIA-Lite Parameterized INT8 Systolic Array AI Accelerator
# =============================================================================
N        ?= 4
SEED     ?= 42
IVERILOG ?= iverilog
VVP      ?= vvp
PYTHON   ?= python3
VERILATOR?= verilator
YOSYS    ?= yosys

RTL_CORE = rtl/mac_pe.sv \
           rtl/input_skew_buffer.sv \
           rtl/output_deskew_buffer.sv \
           rtl/sync_fifo.sv \
           rtl/post_process_unit.sv \
           rtl/systolic_array.sv \
           rtl/accel_controller.sv \
           rtl/systolic_accel_top.sv

SIM_DIR  = sim
VEC_DIR  = $(SIM_DIR)/vectors

.PHONY: all vectors unit sys sim lint synth clean

all: sim

$(SIM_DIR):
	mkdir -p $(SIM_DIR)

vectors: $(SIM_DIR)
	$(PYTHON) scripts/golden_model.py --n $(N) --seed $(SEED) --out $(VEC_DIR)

unit: $(SIM_DIR)
	$(IVERILOG) -g2012 -Wall -o $(SIM_DIR)/tb_mac_pe.vvp rtl/mac_pe.sv tb/tb_mac_pe.sv
	$(VVP) $(SIM_DIR)/tb_mac_pe.vvp
	$(IVERILOG) -g2012 -Wall -o $(SIM_DIR)/tb_sync_fifo.vvp rtl/sync_fifo.sv tb/tb_sync_fifo.sv
	$(VVP) $(SIM_DIR)/tb_sync_fifo.vvp
	$(IVERILOG) -g2012 -Wall -o $(SIM_DIR)/tb_post_process.vvp rtl/post_process_unit.sv tb/tb_post_process.sv
	$(VVP) $(SIM_DIR)/tb_post_process.vvp

sys: vectors
	$(IVERILOG) -g2012 -Wall -Ptb_systolic_accel.N=$(N) -o $(SIM_DIR)/tb_systolic_accel.vvp $(RTL_CORE) tb/tb_systolic_accel.sv
	$(VVP) $(SIM_DIR)/tb_systolic_accel.vvp

sim: unit sys

lint:
	$(VERILATOR) --lint-only -Wall --top-module systolic_accel_top $(RTL_CORE)

synth:
	$(YOSYS) -s scripts/synth_yosys.ys

clean:
	rm -rf $(SIM_DIR)/*.vvp $(SIM_DIR)/*.vcd $(VEC_DIR)

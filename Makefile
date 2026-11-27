SIM ?= iverilog
VVP ?= vvp
VERILATOR ?= verilator
YOSYS ?= yosys

BUILD := sim/tb_pcie_ep.vvp
SYNTH_LOG := sim/yosys-xilinx.log
RTL := rtl/pcie_ep_top.sv
TB := tb/tb_pcie_ep.sv

.PHONY: all test lint synth clean
all: test

$(BUILD): $(RTL) $(TB)
	mkdir -p sim
	$(SIM) -g2012 -s tb_pcie_ep -o $(BUILD) $(RTL) $(TB)

test: $(BUILD)
	$(VVP) $(BUILD)

lint:
	$(VERILATOR) --lint-only -Wall --top-module pcie_ep_top $(RTL)

synth:
	mkdir -p sim
	$(YOSYS) -ql $(SYNTH_LOG) -p 'read_verilog -sv $(RTL); synth_xilinx -family xc7 -top pcie_ep_top; check; stat'
	@grep -E 'Estimated number of LCs|Found and reported|Warnings:' $(SYNTH_LOG) | tail -5

clean:
	rm -f $(BUILD) sim/*.vcd $(SYNTH_LOG)

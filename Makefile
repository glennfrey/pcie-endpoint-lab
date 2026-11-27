SIM ?= iverilog
VVP ?= vvp
VERILATOR ?= verilator
YOSYS ?= yosys

TL_BUILD := sim/tb_pcie_ep.vvp
DL_BUILD := sim/tb_pcie_data_link.vvp
INTEGRATED_BUILD := sim/tb_pcie_ep_dll.vvp
TL_SYNTH_LOG := sim/yosys-xilinx.log
DLL_SYNTH_LOG := sim/yosys-dll-xilinx.log
TL_RTL := rtl/pcie_ep_top.sv
DL_RTL := rtl/pcie_data_link.sv
DLL_RTL := $(TL_RTL) $(DL_RTL) rtl/pcie_ep_dll_top.sv

.PHONY: all test test-tl test-data-link test-integrated lint synth synth-tl synth-dll clean
all: test

test: test-tl test-data-link test-integrated

$(TL_BUILD): $(TL_RTL) tb/tb_pcie_ep.sv
	mkdir -p sim
	$(SIM) -g2012 -s tb_pcie_ep -o $@ $(TL_RTL) tb/tb_pcie_ep.sv

$(DL_BUILD): $(DL_RTL) tb/tb_pcie_data_link.sv
	mkdir -p sim
	$(SIM) -g2012 -s tb_pcie_data_link -o $@ $(DL_RTL) tb/tb_pcie_data_link.sv

$(INTEGRATED_BUILD): $(DLL_RTL) tb/tb_pcie_ep_dll.sv
	mkdir -p sim
	$(SIM) -g2012 -s tb_pcie_ep_dll -o $@ $(DLL_RTL) tb/tb_pcie_ep_dll.sv

test-tl: $(TL_BUILD)
	$(VVP) $(TL_BUILD)

test-data-link: $(DL_BUILD)
	$(VVP) $(DL_BUILD)

test-integrated: $(INTEGRATED_BUILD)
	$(VVP) $(INTEGRATED_BUILD)

lint:
	$(VERILATOR) --lint-only -Wall --top-module pcie_ep_top $(TL_RTL)
	$(VERILATOR) --lint-only -Wall --top-module pcie_ep_dll_top $(DLL_RTL)

synth: synth-tl synth-dll

synth-tl:
	mkdir -p sim
	$(YOSYS) -ql $(TL_SYNTH_LOG) -p 'read_verilog -sv $(TL_RTL); synth_xilinx -family xc7 -top pcie_ep_top; check; stat'
	@grep -E 'Estimated number of LCs|Found and reported|Warnings:' $(TL_SYNTH_LOG)

synth-dll:
	mkdir -p sim
	$(YOSYS) -ql $(DLL_SYNTH_LOG) -p 'read_verilog -sv $(DLL_RTL); synth_xilinx -family xc7 -top pcie_ep_dll_top; check; stat'
	@grep -E 'Estimated number of LCs|Found and reported|Warnings:' $(DLL_SYNTH_LOG)

clean:
	rm -f sim/*.vvp sim/*.vcd $(TL_SYNTH_LOG) $(DLL_SYNTH_LOG)

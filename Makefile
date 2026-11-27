SIM ?= iverilog
VVP ?= vvp
VERILATOR ?= verilator
YOSYS ?= yosys

TL_BUILD := sim/tb_pcie_ep.vvp
DL_BUILD := sim/tb_pcie_data_link.vvp
INTEGRATED_BUILD := sim/tb_pcie_ep_dll.vvp
CODEC_BUILD := sim/tb_pcie_8b10b.vvp
PCS_BUILD := sim/tb_pcie_pcs.vvp
PCS_INTEGRATED_BUILD := sim/tb_pcie_ep_pcs.vvp
PMA_BUILD := sim/tb_pcie_pma.vvp
PMA_INTEGRATED_BUILD := sim/tb_pcie_ep_pma.vvp
TL_SYNTH_LOG := sim/yosys-xilinx.log
DLL_SYNTH_LOG := sim/yosys-dll-xilinx.log
PCS_SYNTH_LOG := sim/yosys-pcs-xilinx.log
PMA_SYNTH_LOG := sim/yosys-pma-xilinx.log
TL_RTL := rtl/pcie_ep_top.sv
DL_RTL := rtl/pcie_data_link.sv
DLL_RTL := $(TL_RTL) $(DL_RTL) rtl/pcie_ep_dll_top.sv
CODEC_RTL := rtl/pcie_8b10b_encoder.v rtl/pcie_8b10b_decoder.v
PCS_RTL := $(CODEC_RTL) rtl/pcie_pcs.sv
PCS_TOP_RTL := $(DLL_RTL) $(PCS_RTL) rtl/pcie_ep_pcs_top.sv
PMA_RTL := rtl/pcie_pma_behavioral.sv
CHANNEL_RTL := rtl/pcie_serial_channel_behavioral.sv
PMA_TEST_RTL := rtl/pcie_8b10b_encoder.v $(PMA_RTL) $(CHANNEL_RTL)
PMA_TOP_RTL := $(PCS_TOP_RTL) $(PMA_RTL) rtl/pcie_ep_pma_top.sv

.PHONY: all test test-tl test-data-link test-integrated test-codec test-pcs \
        test-pcs-integrated test-pma test-pma-integrated lint synth synth-tl \
        synth-dll synth-pcs synth-pma clean
all: test

test: test-tl test-data-link test-integrated test-codec test-pcs \
      test-pcs-integrated test-pma test-pma-integrated

$(TL_BUILD): $(TL_RTL) tb/tb_pcie_ep.sv
	mkdir -p sim
	$(SIM) -g2012 -s tb_pcie_ep -o $@ $(TL_RTL) tb/tb_pcie_ep.sv

$(DL_BUILD): $(DL_RTL) tb/tb_pcie_data_link.sv
	mkdir -p sim
	$(SIM) -g2012 -s tb_pcie_data_link -o $@ $(DL_RTL) tb/tb_pcie_data_link.sv

$(INTEGRATED_BUILD): $(DLL_RTL) tb/tb_pcie_ep_dll.sv
	mkdir -p sim
	$(SIM) -g2012 -s tb_pcie_ep_dll -o $@ $(DLL_RTL) tb/tb_pcie_ep_dll.sv

$(CODEC_BUILD): $(CODEC_RTL) tb/tb_pcie_8b10b.sv
	mkdir -p sim
	$(SIM) -g2012 -s tb_pcie_8b10b -o $@ $(CODEC_RTL) tb/tb_pcie_8b10b.sv

$(PCS_BUILD): $(PCS_RTL) tb/tb_pcie_pcs.sv
	mkdir -p sim
	$(SIM) -g2012 -s tb_pcie_pcs -o $@ $(PCS_RTL) tb/tb_pcie_pcs.sv

$(PCS_INTEGRATED_BUILD): $(PCS_TOP_RTL) tb/tb_pcie_ep_pcs.sv
	mkdir -p sim
	$(SIM) -g2012 -s tb_pcie_ep_pcs -o $@ $(PCS_TOP_RTL) tb/tb_pcie_ep_pcs.sv

$(PMA_BUILD): $(PMA_TEST_RTL) tb/tb_pcie_pma.sv
	mkdir -p sim
	$(SIM) -g2012 -s tb_pcie_pma -o $@ $(PMA_TEST_RTL) tb/tb_pcie_pma.sv

$(PMA_INTEGRATED_BUILD): $(PMA_TOP_RTL) $(CHANNEL_RTL) tb/tb_pcie_ep_pma.sv
	mkdir -p sim
	$(SIM) -g2012 -s tb_pcie_ep_pma -o $@ $(PMA_TOP_RTL) $(CHANNEL_RTL) tb/tb_pcie_ep_pma.sv

test-tl: $(TL_BUILD)
	$(VVP) $(TL_BUILD)

test-data-link: $(DL_BUILD)
	$(VVP) $(DL_BUILD)

test-integrated: $(INTEGRATED_BUILD)
	$(VVP) $(INTEGRATED_BUILD)

test-codec: $(CODEC_BUILD)
	$(VVP) $(CODEC_BUILD)

test-pcs: $(PCS_BUILD)
	$(VVP) $(PCS_BUILD)

test-pcs-integrated: $(PCS_INTEGRATED_BUILD)
	$(VVP) $(PCS_INTEGRATED_BUILD)

test-pma: $(PMA_BUILD)
	$(VVP) $(PMA_BUILD)

test-pma-integrated: $(PMA_INTEGRATED_BUILD)
	$(VVP) $(PMA_INTEGRATED_BUILD)

lint:
	$(VERILATOR) --lint-only -Wall --top-module pcie_ep_top $(TL_RTL)
	$(VERILATOR) --lint-only -Wall --top-module pcie_ep_dll_top $(DLL_RTL)
	$(VERILATOR) --lint-only -Wall --top-module pcie_ep_pcs_top $(PCS_TOP_RTL)
	$(VERILATOR) --lint-only -Wall --top-module pcie_ep_pma_top $(PMA_TOP_RTL)
	$(VERILATOR) --lint-only -Wall --top-module pcie_serial_channel_behavioral $(CHANNEL_RTL)

synth: synth-tl synth-dll synth-pcs synth-pma

synth-tl:
	mkdir -p sim
	$(YOSYS) -ql $(TL_SYNTH_LOG) -p 'read_verilog -sv $(TL_RTL); synth_xilinx -family xc7 -top pcie_ep_top; check; stat'
	@grep -E 'Estimated number of LCs|Found and reported|Warnings:' $(TL_SYNTH_LOG)

synth-dll:
	mkdir -p sim
	$(YOSYS) -ql $(DLL_SYNTH_LOG) -p 'read_verilog -sv $(DLL_RTL); synth_xilinx -family xc7 -top pcie_ep_dll_top; check; stat'
	@grep -E 'Estimated number of LCs|Found and reported|Warnings:' $(DLL_SYNTH_LOG)

synth-pcs:
	mkdir -p sim
	$(YOSYS) -ql $(PCS_SYNTH_LOG) -p 'read_verilog -sv $(PCS_TOP_RTL); synth_xilinx -family xc7 -top pcie_ep_pcs_top; check; stat'
	@grep -E 'Estimated number of LCs|Found and reported|Warnings:' $(PCS_SYNTH_LOG)

synth-pma:
	mkdir -p sim
	$(YOSYS) -ql $(PMA_SYNTH_LOG) -p 'read_verilog -sv $(PMA_TOP_RTL); synth_xilinx -family xc7 -top pcie_ep_pma_top; check; stat'
	@grep -E 'Estimated number of LCs|Found and reported|Warnings:' $(PMA_SYNTH_LOG)

clean:
	rm -f sim/*.vvp sim/*.vcd $(TL_SYNTH_LOG) $(DLL_SYNTH_LOG) $(PCS_SYNTH_LOG) $(PMA_SYNTH_LOG)

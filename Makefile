SIM ?= iverilog
VVP ?= vvp
BUILD := sim/tb_pcie_ep.vvp
RTL := rtl/pcie_ep_top.sv
TB := tb/tb_pcie_ep.sv

.PHONY: all test clean
all: test

$(BUILD): $(RTL) $(TB)
	mkdir -p sim
	$(SIM) -g2012 -s tb_pcie_ep -o $(BUILD) $(RTL) $(TB)

test: $(BUILD)
	$(VVP) $(BUILD)

clean:
	rm -f $(BUILD) sim/*.vcd

// Functional-coverage reference for a full SystemVerilog/UVM simulator.
// Sample from PCS monitors; these bins are not a coverage-closure claim.
class pcie_pcs_coverage;
    logic [2:0] ltssm_state;
    logic       rx_aligned;
    logic       dl_tx_transfer;
    logic       dl_tx_eop;
    logic       dl_rx_transfer;
    logic       dl_rx_sop;
    logic       dl_rx_eop;
    logic       dl_rx_stall;
    logic       code_error_seen;
    logic       disparity_error_seen;
    logic       overflow_seen;
    logic       underflow_seen;

    covergroup pcs_cg;
        cp_state: coverpoint ltssm_state {
            bins detect   = {3'd0};
            bins polling  = {3'd1};
            bins config   = {3'd2};
            bins l0       = {3'd3};
            bins recovery = {3'd4};
        }
        cp_aligned: coverpoint rx_aligned;
        cp_tx_eop: coverpoint dl_tx_eop iff (dl_tx_transfer);
        cp_rx_sop: coverpoint dl_rx_sop iff (dl_rx_transfer);
        cp_rx_eop: coverpoint dl_rx_eop iff (dl_rx_transfer);
        cp_rx_stall: coverpoint dl_rx_stall {bins seen={1};}
        cp_code_error: coverpoint code_error_seen {bins seen={1};}
        cp_disparity_error: coverpoint disparity_error_seen {bins seen={1};}
        cp_overflow: coverpoint overflow_seen {bins seen={1};}
        cp_underflow: coverpoint underflow_seen {bins seen={1};}
        cx_state_aligned: cross cp_state, cp_aligned;
    endgroup

    function new();
        pcs_cg = new();
    endfunction

    function void sample();
        pcs_cg.sample();
    endfunction
endclass

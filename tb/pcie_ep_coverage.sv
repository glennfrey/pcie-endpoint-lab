// Functional-coverage reference for a full SystemVerilog/UVM simulator.
// Sample this from the RX monitor after an entire request is observed.
class pcie_ep_coverage;
    logic [2:0] fmt;
    logic [4:0] typ;
    logic [9:0] length;
    logic [3:0] first_be;
    logic [5:0] cfg_reg;
    logic       bar_hit;
    logic       memory_enable;
    logic       rx_stall_seen;
    logic       tx_stall_seen;
    logic [3:0] error_code;

    covergroup request_cg;
        cp_fmt:   coverpoint fmt {
            bins read_req  = {3'b000};
            bins write_req = {3'b010};
            bins injected_other = default;
        }
        cp_type:  coverpoint typ {
            bins memory = {5'b00000};
            bins config_type0 = {5'b00100};
            bins injected_other = default;
        }
        cp_cfg_reg: coverpoint cfg_reg {
            bins id = {6'h00};
            bins command_status = {6'h01};
            bins class_revision = {6'h02};
            bins header = {6'h03};
            bins bar0 = {6'h04};
            bins other[] = {[6'h05:6'h3f]};
        }
        cp_len:   coverpoint length {
            bins one          = {1};
            bins small        = {[2:4]};
            bins medium       = {[5:16]};
            bins maximum      = {32};
            bins invalid_zero = {0};
            bins invalid_large = {[33:1023]};
        }
        cp_be:    coverpoint first_be {
            bins full = {4'hf};
            bins partial[] = {[4'h1:4'he]};
        }
        cp_bar:   coverpoint bar_hit {bins miss={0}; bins hit={1};}
        cp_mse:   coverpoint memory_enable {bins disabled={0}; bins enabled={1};}
        cp_error: coverpoint error_code {
            bins none={0};
            bins each_error[]={[1:7]};
        }
        cx_len_bar: cross cp_len, cp_bar;
    endgroup

    covergroup flow_cg;
        cp_rx_stall: coverpoint rx_stall_seen {bins seen={1};}
        cp_tx_stall: coverpoint tx_stall_seen {bins seen={1};}
    endgroup

    function new();
        request_cg = new();
        flow_cg    = new();
    endfunction

    function void sample_request();
        request_cg.sample();
    endfunction

    function void sample_flow();
        flow_cg.sample();
    endfunction
endclass

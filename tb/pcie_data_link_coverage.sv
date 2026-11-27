// Functional-coverage reference for a full SystemVerilog/UVM simulator.
// Sample from DLLP/link monitors; these bins are not a coverage-closure claim.
class pcie_data_link_coverage #(parameter int RETRY_DEPTH = 4);
    logic [2:0]  dllp_type;
    logic [11:0] observed_seq;
    logic [4:0]  retry_occupancy;
    logic        replay_seen;
    logic        lcrc_error_seen;
    logic        duplicate_seen;
    logic        future_sequence_seen;
    logic        link_tx_stall;
    logic        tl_rx_stall;

    covergroup data_link_cg;
        cp_dllp: coverpoint dllp_type {
            bins ack     = {3'd0};
            bins nak     = {3'd1};
            bins init1   = {3'd2};
            bins init2   = {3'd3};
            bins update  = {3'd4};
        }
        cp_sequence: coverpoint observed_seq {
            bins first = {12'h000};
            bins second = {12'h001};
            bins maximum = {12'hfff};
            bins others[] = {[12'h002:12'hffe]};
        }
        cp_retry: coverpoint retry_occupancy {
            bins empty = {0};
            bins occupied[] = {[1:RETRY_DEPTH-1]};
            bins full = {RETRY_DEPTH};
        }
        cp_replay: coverpoint replay_seen {bins seen={1};}
        cp_lcrc_error: coverpoint lcrc_error_seen {bins seen={1};}
        cp_duplicate: coverpoint duplicate_seen {bins seen={1};}
        cp_future: coverpoint future_sequence_seen {bins seen={1};}
        cp_link_stall: coverpoint link_tx_stall {bins seen={1};}
        cp_tl_stall: coverpoint tl_rx_stall {bins seen={1};}
        cx_retry_replay: cross cp_retry, cp_replay;
    endgroup

    function new();
        data_link_cg = new();
    endfunction

    function void sample();
        data_link_cg.sample();
    endfunction
endclass

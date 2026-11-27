// Functional-coverage reference for a full SystemVerilog/UVM simulator.
// Sample from serial PMA/channel monitors; not a coverage-closure claim.
class pcie_pma_coverage;
    logic        tx_code_valid;
    logic        rx_code_valid;
    logic        rx_locked;
    logic        explicit_realign;
    logic        pcs_error_realign;
    logic [3:0]  rx_bit_offset;
    logic [31:0] rx_lock_count;
    logic        bit_error_seen;
    logic        bit_slip_seen;
    logic        link_up;
    logic        post_recovery_transfer;

    covergroup pma_cg;
        cp_tx_valid: coverpoint tx_code_valid;
        cp_rx_valid: coverpoint rx_code_valid;
        cp_locked: coverpoint rx_locked;
        cp_explicit_realign: coverpoint explicit_realign {bins seen={1};}
        cp_error_realign: coverpoint pcs_error_realign {bins seen={1};}
        cp_bit_offset: coverpoint rx_bit_offset {
            bins zero      = {0};
            bins displaced = {[1:9]};
        }
        cp_lock_count: coverpoint rx_lock_count {
            bins first_lock = {1};
            bins relocked   = {[2:$]};
        }
        cp_bit_error: coverpoint bit_error_seen {bins seen={1};}
        cp_bit_slip: coverpoint bit_slip_seen {bins seen={1};}
        cp_link_up: coverpoint link_up;
        cp_post_recovery_transfer: coverpoint post_recovery_transfer {
            bins seen={1};
        }
        cx_lock_valid: cross cp_locked, cp_rx_valid;
    endgroup

    function new();
        pma_cg = new();
    endfunction

    function void sample();
        pma_cg.sample();
    endfunction
endclass

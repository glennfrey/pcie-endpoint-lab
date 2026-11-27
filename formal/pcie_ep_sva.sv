// Bind or instantiate these assertions with a simulator that supports SVA.
module pcie_ep_sva (
    input logic        clk,
    input logic        rst_n,
    input logic        rx_valid,
    input logic        rx_ready,
    input logic        rx_sop,
    input logic        rx_eop,
    input logic [31:0] rx_data,
    input logic        tx_valid,
    input logic        tx_ready,
    input logic        tx_sop,
    input logic        tx_eop,
    input logic [31:0] tx_data,
    input logic        error_valid,
    input logic [3:0]  error_code,
    input logic [7:0]  credit_cplh,
    input logic [11:0] credit_cpld
);

    default clocking cb @(posedge clk); endclocking

    // A stalled transmitter must retain valid, payload, and framing.
    ap_tx_stable: assert property (
        disable iff (!rst_n)
        tx_valid && !tx_ready |=> tx_valid &&
            $stable({tx_data, tx_sop, tx_eop})
    );

    ap_tx_controls_known: assert property (
        disable iff (!rst_n)
        tx_valid |-> !$isunknown({tx_data, tx_sop, tx_eop})
    );

    ap_rx_controls_known: assert property (
        disable iff (!rst_n)
        rx_valid && rx_ready |-> !$isunknown({rx_data, rx_sop, rx_eop})
    );

    ap_error_code_valid: assert property (
        disable iff (!rst_n)
        error_valid |-> (error_code inside {[1:7]})
    );

    // A completion may launch only while a header credit is available.
    ap_tx_has_header_credit: assert property (
        disable iff (!rst_n)
        tx_valid && tx_ready && tx_sop |-> (credit_cplh != 0)
    );

    // A liveness assertion for eventual TX progress requires a separate
    // fairness assumption that tx_ready eventually rises. Do not assert such
    // progress for an unconstrained environment.

    cp_rx_beat:       cover property (rx_valid && rx_ready);
    cp_rx_single_dw:  cover property (rx_valid && rx_ready && rx_sop && rx_eop);
    cp_cfg0_read:     cover property (rx_valid && rx_ready && rx_sop &&
                                      rx_data[31:24] == 8'h04);
    cp_cfg0_write:    cover property (rx_valid && rx_ready && rx_sop &&
                                      rx_data[31:24] == 8'h44);
    cp_tx_stall:      cover property (tx_valid && !tx_ready);
    cp_tx_packet:     cover property (tx_valid && tx_ready && tx_eop);
    cp_credit_low:    cover property (credit_cplh == 0 || credit_cpld == 0);

endmodule

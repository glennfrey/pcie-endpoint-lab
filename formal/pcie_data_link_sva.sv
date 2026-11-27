// Data Link assertion starters for a simulator/formal tool with SVA support.
module pcie_data_link_sva #(
    parameter int RETRY_DEPTH = 4
) (
    input logic        clk,
    input logic        rst_n,
    input logic        dl_up,
    input logic        link_active,
    input logic        tl_rx_valid,
    input logic        tl_rx_ready,
    input logic        tl_rx_sop,
    input logic        tl_rx_eop,
    input logic [31:0] tl_rx_data,
    input logic        link_tx_valid,
    input logic        link_tx_ready,
    input logic        link_tx_sop,
    input logic        link_tx_eop,
    input logic [15:0] link_tx_data,
    input logic        dllp_tx_valid,
    input logic        dllp_tx_ready,
    input logic [2:0]  dllp_tx_type,
    input logic [11:0] dllp_tx_seq,
    input logic [7:0]  dllp_tx_cplh,
    input logic [11:0] dllp_tx_cpld,
    input logic [4:0]  retry_occupancy,
    input logic [31:0] replay_count,
    input logic [31:0] lcrc_error_count,
    input logic [31:0] duplicate_count,
    input logic [31:0] sequence_error_count
);

    default clocking cb @(posedge clk); endclocking

    ap_link_tx_stable: assert property (
        disable iff (!rst_n)
        link_tx_valid && !link_tx_ready |=> link_tx_valid &&
            $stable({link_tx_data, link_tx_sop, link_tx_eop})
    );

    ap_tl_rx_stable: assert property (
        disable iff (!rst_n)
        tl_rx_valid && !tl_rx_ready |=> tl_rx_valid &&
            $stable({tl_rx_data, tl_rx_sop, tl_rx_eop})
    );

    ap_dllp_tx_stable: assert property (
        disable iff (!rst_n)
        dllp_tx_valid && !dllp_tx_ready |=> dllp_tx_valid &&
            $stable({dllp_tx_type, dllp_tx_seq, dllp_tx_cplh, dllp_tx_cpld})
    );

    ap_retry_bounded: assert property (
        disable iff (!rst_n) retry_occupancy <= RETRY_DEPTH
    );

    ap_active_requires_dl_up: assert property (
        disable iff (!rst_n) link_active |-> dl_up
    );

    cp_ack: cover property (dllp_tx_valid && dllp_tx_ready &&
                            dllp_tx_type == 3'd0);
    cp_nak: cover property (dllp_tx_valid && dllp_tx_ready &&
                            dllp_tx_type == 3'd1);
    cp_replay: cover property (replay_count != $past(replay_count));
    cp_lcrc_error: cover property (
        lcrc_error_count != $past(lcrc_error_count));
    cp_duplicate: cover property (
        duplicate_count != $past(duplicate_count));
    cp_sequence_error: cover property (
        sequence_error_count != $past(sequence_error_count));
    cp_retry_full: cover property (retry_occupancy == RETRY_DEPTH);

endmodule

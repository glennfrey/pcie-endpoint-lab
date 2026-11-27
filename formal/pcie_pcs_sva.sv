// PCS assertion starters for a simulator/formal tool with SVA support.
module pcie_pcs_sva (
    input logic        clk,
    input logic        rst_n,
    input logic        link_up,
    input logic [2:0]  ltssm_state,
    input logic        rx_aligned,
    input logic        dl_rx_valid,
    input logic        dl_rx_ready,
    input logic        dl_rx_sop,
    input logic        dl_rx_eop,
    input logic [15:0] dl_rx_data,
    input logic        tx_code_valid,
    input logic [9:0]  tx_code,
    input logic [31:0] code_error_count,
    input logic [31:0] disparity_error_count,
    input logic [31:0] rx_overflow_count,
    input logic [31:0] tx_underflow_count
);

    default clocking cb @(posedge clk); endclocking

    ap_dl_rx_stable: assert property (
        disable iff (!rst_n)
        dl_rx_valid && !dl_rx_ready |=> dl_rx_valid &&
            $stable({dl_rx_data, dl_rx_sop, dl_rx_eop})
    );

    ap_l0_when_up: assert property (
        disable iff (!rst_n) link_up |-> (ltssm_state == 3'd3)
    );

    ap_aligned_when_up: assert property (
        disable iff (!rst_n) link_up |-> rx_aligned
    );

    ap_code_error_monotonic: assert property (
        disable iff (!rst_n) code_error_count >= $past(code_error_count)
    );
    ap_disparity_error_monotonic: assert property (
        disable iff (!rst_n) disparity_error_count >=
                              $past(disparity_error_count)
    );
    ap_overflow_monotonic: assert property (
        disable iff (!rst_n) rx_overflow_count >= $past(rx_overflow_count)
    );
    ap_underflow_monotonic: assert property (
        disable iff (!rst_n) tx_underflow_count >= $past(tx_underflow_count)
    );

    cp_training: cover property (ltssm_state == 3'd1);
    cp_configuration: cover property (ltssm_state == 3'd2);
    cp_l0: cover property (link_up && rx_aligned);
    cp_recovery: cover property (ltssm_state == 3'd4);
    cp_tlp_start: cover property (dl_rx_valid && dl_rx_ready && dl_rx_sop);
    cp_tlp_end: cover property (dl_rx_valid && dl_rx_ready && dl_rx_eop);
    cp_rx_stall: cover property (dl_rx_valid && !dl_rx_ready);
    cp_code_error: cover property (
        code_error_count != $past(code_error_count));
    cp_disparity_error: cover property (
        disparity_error_count != $past(disparity_error_count));
    cp_line_activity: cover property (tx_code_valid && $changed(tx_code));

endmodule

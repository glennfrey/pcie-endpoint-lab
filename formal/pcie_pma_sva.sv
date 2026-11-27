// Behavioral PMA assertion starters for a simulator/formal tool with SVA support.
// These properties describe the simulation model, not analog CDR behavior.
module pcie_pma_sva (
    input logic        bit_clk,
    input logic        rst_n,
    input logic        tx_code_valid,
    input logic        rx_code_valid,
    input logic        rx_locked,
    input logic        realign,
    input logic [3:0]  rx_bit_offset,
    input logic [31:0] rx_lock_count
);

    default clocking cb @(posedge bit_clk); endclocking

    ap_valid_requires_lock: assert property (
        disable iff (!rst_n) rx_code_valid |-> rx_locked
    );

    ap_locked_offset_zero: assert property (
        disable iff (!rst_n) rx_locked |-> (rx_bit_offset == 0)
    );

    ap_unlocked_offset_in_range: assert property (
        disable iff (!rst_n) rx_bit_offset <= 4'd9
    );

    ap_realign_unlocks: assert property (
        disable iff (!rst_n) realign |=> !rx_locked && !rx_code_valid
    );

    ap_lock_count_monotonic: assert property (
        disable iff (!rst_n) rx_lock_count >= $past(rx_lock_count)
    );

    ap_lock_count_step: assert property (
        disable iff (!rst_n)
        $rose(rx_locked) |=> rx_lock_count == ($past(rx_lock_count) + 1'b1)
    );

    cp_initial_lock: cover property (
        $rose(rx_locked) && (rx_lock_count == 0)
    );
    cp_relock: cover property (
        $rose(rx_locked) && (rx_lock_count != 0)
    );
    cp_explicit_realign: cover property (realign);
    cp_displaced_search: cover property (
        !rx_locked && (rx_bit_offset != 0)
    );
    cp_tx_activity: cover property (tx_code_valid);
    cp_rx_activity: cover property (rx_code_valid);

endmodule

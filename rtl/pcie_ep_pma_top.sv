// Phase 4 integration: TL + DLL + PCS + behavioral serial PMA.
// External transport is one LSB-first serial bit per bit_clk in each direction.
// DLLPs remain on the validated sideband. This is not a hardware transceiver.
module pcie_ep_pma_top #(
    parameter int MAX_TLP_DW = 32,
    parameter int RETRY_DEPTH = 4,
    parameter int CPLH_INIT = 2,
    parameter int CPLD_INIT = 128,
    parameter logic [15:0] VENDOR_ID = 16'hf1e0,
    parameter logic [15:0] DEVICE_ID = 16'he001,
    parameter logic [23:0] CLASS_CODE = 24'h058000,
    parameter logic [7:0] REVISION_ID = 8'h01,
    parameter logic [7:0] CFG_BUS = 8'h00,
    parameter logic [4:0] CFG_DEVICE = 5'h00,
    parameter logic [2:0] CFG_FUNCTION = 3'h0,
    parameter logic [7:0] INIT_CPLH = 8'd16,
    parameter logic [11:0] INIT_CPLD = 12'd64
) (
    input  logic        clk,
    input  logic        bit_clk,
    input  logic        rst_n,
    input  logic        pcs_enable,
    input  logic        pcs_retrain,
    input  logic        pma_realign,

    input  logic        rx_serial,
    output logic        tx_serial,

    input  logic        dllp_rx_valid,
    output logic        dllp_rx_ready,
    input  logic [2:0]  dllp_rx_type,
    input  logic [11:0] dllp_rx_seq,
    input  logic [7:0]  dllp_rx_cplh,
    input  logic [11:0] dllp_rx_cpld,

    output logic        dllp_tx_valid,
    input  logic        dllp_tx_ready,
    output logic [2:0]  dllp_tx_type,
    output logic [11:0] dllp_tx_seq,
    output logic [7:0]  dllp_tx_cplh,
    output logic [11:0] dllp_tx_cpld,

    input  logic        local_update_valid,
    input  logic [7:0]  local_update_cplh,
    input  logic [11:0] local_update_cpld,

    output logic        link_up,
    output logic [2:0]  ltssm_state,
    output logic        rx_aligned,
    output logic        pma_rx_locked,
    output logic [3:0]  pma_rx_bit_offset,
    output logic [31:0] pma_rx_lock_count,
    output logic        link_active,
    output logic        cfg_memory_enable,
    output logic [31:0] cfg_bar0_base,
    output logic [31:0] cfg_bar0_mask,
    output logic [15:0] cfg_completer_id,
    output logic        error_valid,
    output logic [3:0]  error_code,
    output logic [7:0]  credit_cplh,
    output logic [11:0] credit_cpld,

    output logic [11:0] next_tx_seq,
    output logic [11:0] next_rx_seq,
    output logic [4:0]  retry_occupancy,
    output logic [31:0] replay_count,
    output logic [31:0] lcrc_error_count,
    output logic [31:0] duplicate_count,
    output logic [31:0] sequence_error_count,

    output logic [31:0] ts1_sent_count,
    output logic [31:0] ts2_sent_count,
    output logic [31:0] code_error_count,
    output logic [31:0] disparity_error_count,
    output logic [31:0] framing_error_count,
    output logic [31:0] rx_overflow_count,
    output logic [31:0] tx_underflow_count
);

    logic phy_tx_valid;
    logic [9:0] phy_tx_code;
    logic pma_rx_code_valid;
    logic [9:0] pma_rx_code;
    logic [31:0] previous_code_errors;
    logic [31:0] previous_disparity_errors;
    logic pcs_error_realign;
    logic pma_realign_request;

    assign pcs_error_realign =
        (code_error_count != previous_code_errors) ||
        (disparity_error_count != previous_disparity_errors);
    assign pma_realign_request = pma_realign || pcs_retrain ||
                                 pcs_error_realign;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            previous_code_errors <= 0;
            previous_disparity_errors <= 0;
        end else begin
            previous_code_errors <= code_error_count;
            previous_disparity_errors <= disparity_error_count;
        end
    end

    pcie_ep_pcs_top #(
        .MAX_TLP_DW(MAX_TLP_DW), .RETRY_DEPTH(RETRY_DEPTH),
        .CPLH_INIT(CPLH_INIT), .CPLD_INIT(CPLD_INIT),
        .VENDOR_ID(VENDOR_ID), .DEVICE_ID(DEVICE_ID),
        .CLASS_CODE(CLASS_CODE), .REVISION_ID(REVISION_ID),
        .CFG_BUS(CFG_BUS), .CFG_DEVICE(CFG_DEVICE),
        .CFG_FUNCTION(CFG_FUNCTION), .INIT_CPLH(INIT_CPLH),
        .INIT_CPLD(INIT_CPLD)
    ) pcs_endpoint (
        .clk(clk), .rst_n(rst_n), .pcs_enable(pcs_enable),
        .pcs_retrain(pcs_retrain), .phy_rx_valid(pma_rx_code_valid),
        .phy_rx_code(pma_rx_code), .phy_tx_valid(phy_tx_valid),
        .phy_tx_code(phy_tx_code),
        .dllp_rx_valid(dllp_rx_valid), .dllp_rx_ready(dllp_rx_ready),
        .dllp_rx_type(dllp_rx_type), .dllp_rx_seq(dllp_rx_seq),
        .dllp_rx_cplh(dllp_rx_cplh), .dllp_rx_cpld(dllp_rx_cpld),
        .dllp_tx_valid(dllp_tx_valid), .dllp_tx_ready(dllp_tx_ready),
        .dllp_tx_type(dllp_tx_type), .dllp_tx_seq(dllp_tx_seq),
        .dllp_tx_cplh(dllp_tx_cplh), .dllp_tx_cpld(dllp_tx_cpld),
        .local_update_valid(local_update_valid),
        .local_update_cplh(local_update_cplh),
        .local_update_cpld(local_update_cpld), .link_up(link_up),
        .ltssm_state(ltssm_state), .rx_aligned(rx_aligned),
        .link_active(link_active), .cfg_memory_enable(cfg_memory_enable),
        .cfg_bar0_base(cfg_bar0_base), .cfg_bar0_mask(cfg_bar0_mask),
        .cfg_completer_id(cfg_completer_id), .error_valid(error_valid),
        .error_code(error_code), .credit_cplh(credit_cplh),
        .credit_cpld(credit_cpld), .next_tx_seq(next_tx_seq),
        .next_rx_seq(next_rx_seq), .retry_occupancy(retry_occupancy),
        .replay_count(replay_count), .lcrc_error_count(lcrc_error_count),
        .duplicate_count(duplicate_count),
        .sequence_error_count(sequence_error_count),
        .ts1_sent_count(ts1_sent_count), .ts2_sent_count(ts2_sent_count),
        .code_error_count(code_error_count),
        .disparity_error_count(disparity_error_count),
        .framing_error_count(framing_error_count),
        .rx_overflow_count(rx_overflow_count),
        .tx_underflow_count(tx_underflow_count)
    );

    pcie_pma_behavioral pma (
        .tx_clk(clk), .bit_clk(bit_clk), .rst_n(rst_n),
        .tx_code_valid(phy_tx_valid), .tx_code(phy_tx_code),
        .tx_serial(tx_serial), .rx_serial(rx_serial),
        .realign(pma_realign_request), .rx_code_valid(pma_rx_code_valid),
        .rx_code(pma_rx_code), .rx_locked(pma_rx_locked),
        .rx_bit_offset(pma_rx_bit_offset), .rx_lock_count(pma_rx_lock_count)
    );

endmodule

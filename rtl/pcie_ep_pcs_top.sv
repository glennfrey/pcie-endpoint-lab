// Phase 3 integration: Transaction + Data Link + educational Gen1 x1 PCS.
// DLLPs remain a validated sideband and are not encoded onto the 10-bit link.
module pcie_ep_pcs_top #(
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
    input  logic        rst_n,
    input  logic        pcs_enable,
    input  logic        pcs_retrain,

    input  logic        phy_rx_valid,
    input  logic [9:0]  phy_rx_code,
    output logic        phy_tx_valid,
    output logic [9:0]  phy_tx_code,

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

    logic pcs_rx_valid, pcs_rx_ready, pcs_rx_sop, pcs_rx_eop;
    logic unused_link_tx_sop;
    logic [15:0] pcs_rx_data;
    logic pcs_tx_valid, pcs_tx_ready, pcs_tx_eop;
    logic [15:0] pcs_tx_data;
    logic [7:0] pcs_rx_link_number;
    logic [4:0] pcs_rx_lane_number;

    pcie_ep_dll_top #(
        .MAX_TLP_DW(MAX_TLP_DW), .RETRY_DEPTH(RETRY_DEPTH),
        .CPLH_INIT(CPLH_INIT), .CPLD_INIT(CPLD_INIT),
        .VENDOR_ID(VENDOR_ID), .DEVICE_ID(DEVICE_ID),
        .CLASS_CODE(CLASS_CODE), .REVISION_ID(REVISION_ID),
        .CFG_BUS(CFG_BUS), .CFG_DEVICE(CFG_DEVICE),
        .CFG_FUNCTION(CFG_FUNCTION), .INIT_CPLH(INIT_CPLH),
        .INIT_CPLD(INIT_CPLD)
    ) dll_endpoint (
        .clk(clk), .rst_n(rst_n), .dl_up(link_up),
        .link_rx_valid(pcs_rx_valid), .link_rx_ready(pcs_rx_ready),
        .link_rx_sop(pcs_rx_sop), .link_rx_eop(pcs_rx_eop),
        .link_rx_data(pcs_rx_data), .link_tx_valid(pcs_tx_valid),
        .link_tx_ready(pcs_tx_ready), .link_tx_sop(unused_link_tx_sop),
        .link_tx_eop(pcs_tx_eop), .link_tx_data(pcs_tx_data),
        .dllp_rx_valid(dllp_rx_valid), .dllp_rx_ready(dllp_rx_ready),
        .dllp_rx_type(dllp_rx_type), .dllp_rx_seq(dllp_rx_seq),
        .dllp_rx_cplh(dllp_rx_cplh), .dllp_rx_cpld(dllp_rx_cpld),
        .dllp_tx_valid(dllp_tx_valid), .dllp_tx_ready(dllp_tx_ready),
        .dllp_tx_type(dllp_tx_type), .dllp_tx_seq(dllp_tx_seq),
        .dllp_tx_cplh(dllp_tx_cplh), .dllp_tx_cpld(dllp_tx_cpld),
        .local_update_valid(local_update_valid),
        .local_update_cplh(local_update_cplh),
        .local_update_cpld(local_update_cpld), .link_active(link_active),
        .cfg_memory_enable(cfg_memory_enable), .cfg_bar0_base(cfg_bar0_base),
        .cfg_bar0_mask(cfg_bar0_mask), .cfg_completer_id(cfg_completer_id),
        .error_valid(error_valid), .error_code(error_code),
        .credit_cplh(credit_cplh), .credit_cpld(credit_cpld),
        .next_tx_seq(next_tx_seq), .next_rx_seq(next_rx_seq),
        .retry_occupancy(retry_occupancy), .replay_count(replay_count),
        .lcrc_error_count(lcrc_error_count), .duplicate_count(duplicate_count),
        .sequence_error_count(sequence_error_count)
    );

    pcie_pcs pcs (
        .clk(clk), .rst_n(rst_n), .enable(pcs_enable), .retrain(pcs_retrain),
        .rx_code_valid(phy_rx_valid), .rx_code(phy_rx_code),
        .tx_code_valid(phy_tx_valid), .tx_code(phy_tx_code),
        .dl_tx_valid(pcs_tx_valid), .dl_tx_ready(pcs_tx_ready),
        .dl_tx_eop(pcs_tx_eop), .dl_tx_data(pcs_tx_data),
        .dl_rx_valid(pcs_rx_valid), .dl_rx_ready(pcs_rx_ready),
        .dl_rx_sop(pcs_rx_sop), .dl_rx_eop(pcs_rx_eop),
        .dl_rx_data(pcs_rx_data),
        .link_up(link_up), .ltssm_state(ltssm_state), .rx_aligned(rx_aligned),
        .rx_link_number(pcs_rx_link_number), .rx_lane_number(pcs_rx_lane_number),
        .ts1_sent_count(ts1_sent_count), .ts2_sent_count(ts2_sent_count),
        .code_error_count(code_error_count),
        .disparity_error_count(disparity_error_count),
        .framing_error_count(framing_error_count),
        .rx_overflow_count(rx_overflow_count),
        .tx_underflow_count(tx_underflow_count)
    );

    logic unused_pcs_status;
    always_comb unused_pcs_status =
        ^{pcs_rx_link_number, pcs_rx_lane_number, unused_link_tx_sop};
endmodule

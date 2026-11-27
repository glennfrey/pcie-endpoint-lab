// Phase 2 integration: educational Data Link + Transaction Layer endpoint.
// External TLPs use a 16-bit link stream; DLLPs remain a validated sideband.
module pcie_ep_dll_top #(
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
    input  logic        dl_up,

    input  logic        link_rx_valid,
    output logic        link_rx_ready,
    input  logic        link_rx_sop,
    input  logic        link_rx_eop,
    input  logic [15:0] link_rx_data,

    output logic        link_tx_valid,
    input  logic        link_tx_ready,
    output logic        link_tx_sop,
    output logic        link_tx_eop,
    output logic [15:0] link_tx_data,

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
    output logic [31:0] sequence_error_count
);

    logic tl_rx_valid, tl_rx_ready, tl_rx_sop, tl_rx_eop;
    logic [31:0] tl_rx_data;
    logic tl_tx_valid, tl_tx_ready, tl_tx_sop, tl_tx_eop;
    logic [31:0] tl_tx_data;
    logic fc_update_valid;
    logic [7:0] fc_update_cplh;
    logic [11:0] fc_update_cpld;

    pcie_ep_top #(
        .MAX_LEN_DW(MAX_TLP_DW), .CPLH_INIT(CPLH_INIT),
        .CPLD_INIT(CPLD_INIT), .VENDOR_ID(VENDOR_ID),
        .DEVICE_ID(DEVICE_ID), .CLASS_CODE(CLASS_CODE),
        .REVISION_ID(REVISION_ID), .CFG_BUS(CFG_BUS),
        .CFG_DEVICE(CFG_DEVICE), .CFG_FUNCTION(CFG_FUNCTION)
    ) transaction_layer (
        .clk(clk), .rst_n(rst_n),
        .rx_valid(tl_rx_valid), .rx_ready(tl_rx_ready),
        .rx_sop(tl_rx_sop), .rx_eop(tl_rx_eop), .rx_data(tl_rx_data),
        .tx_valid(tl_tx_valid), .tx_ready(tl_tx_ready),
        .tx_sop(tl_tx_sop), .tx_eop(tl_tx_eop), .tx_data(tl_tx_data),
        .cfg_memory_enable(cfg_memory_enable), .cfg_bar0_base(cfg_bar0_base),
        .cfg_bar0_mask(cfg_bar0_mask), .cfg_completer_id(cfg_completer_id),
        .fc_update_valid(fc_update_valid), .fc_update_cplh(fc_update_cplh),
        .fc_update_cpld(fc_update_cpld), .error_valid(error_valid),
        .error_code(error_code), .credit_cplh(credit_cplh),
        .credit_cpld(credit_cpld)
    );

    pcie_data_link #(
        .MAX_TLP_DW(MAX_TLP_DW), .RETRY_DEPTH(RETRY_DEPTH),
        .INIT_CPLH(INIT_CPLH), .INIT_CPLD(INIT_CPLD)
    ) data_link (
        .clk(clk), .rst_n(rst_n), .dl_up(dl_up),
        .tl_rx_valid(tl_rx_valid), .tl_rx_ready(tl_rx_ready),
        .tl_rx_sop(tl_rx_sop), .tl_rx_eop(tl_rx_eop), .tl_rx_data(tl_rx_data),
        .tl_tx_valid(tl_tx_valid), .tl_tx_ready(tl_tx_ready),
        .tl_tx_sop(tl_tx_sop), .tl_tx_eop(tl_tx_eop), .tl_tx_data(tl_tx_data),
        .link_rx_valid(link_rx_valid), .link_rx_ready(link_rx_ready),
        .link_rx_sop(link_rx_sop), .link_rx_eop(link_rx_eop),
        .link_rx_data(link_rx_data), .link_tx_valid(link_tx_valid),
        .link_tx_ready(link_tx_ready), .link_tx_sop(link_tx_sop),
        .link_tx_eop(link_tx_eop), .link_tx_data(link_tx_data),
        .dllp_rx_valid(dllp_rx_valid), .dllp_rx_ready(dllp_rx_ready),
        .dllp_rx_type(dllp_rx_type), .dllp_rx_seq(dllp_rx_seq),
        .dllp_rx_cplh(dllp_rx_cplh), .dllp_rx_cpld(dllp_rx_cpld),
        .dllp_tx_valid(dllp_tx_valid), .dllp_tx_ready(dllp_tx_ready),
        .dllp_tx_type(dllp_tx_type), .dllp_tx_seq(dllp_tx_seq),
        .dllp_tx_cplh(dllp_tx_cplh), .dllp_tx_cpld(dllp_tx_cpld),
        .local_update_valid(local_update_valid),
        .local_update_cplh(local_update_cplh),
        .local_update_cpld(local_update_cpld),
        .fc_update_valid(fc_update_valid), .fc_update_cplh(fc_update_cplh),
        .fc_update_cpld(fc_update_cpld), .link_active(link_active),
        .next_tx_seq(next_tx_seq), .next_rx_seq(next_rx_seq),
        .retry_occupancy(retry_occupancy), .replay_count(replay_count),
        .lcrc_error_count(lcrc_error_count),
        .duplicate_count(duplicate_count),
        .sequence_error_count(sequence_error_count)
    );

endmodule

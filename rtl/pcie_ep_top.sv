// Educational PCIe transaction-layer endpoint model.
// Supports selected Type 0 Configuration and 3DW Memory requests, plus CplD.
// This is NOT a complete or PCI-SIG-compliant PCIe controller.
module pcie_ep_top #(
    parameter int MAX_LEN_DW = 32,
    parameter int CPLH_INIT  = 2,
    parameter int CPLD_INIT  = 128,
    // Illustrative educational values, not allocated PCI-SIG identifiers.
    parameter logic [15:0] VENDOR_ID   = 16'hf1e0,
    parameter logic [15:0] DEVICE_ID   = 16'he001,
    parameter logic [23:0] CLASS_CODE  = 24'h058000,
    parameter logic [7:0]  REVISION_ID = 8'h01,
    parameter logic [7:0]  CFG_BUS     = 8'h00,
    parameter logic [4:0]  CFG_DEVICE  = 5'h00,
    parameter logic [2:0]  CFG_FUNCTION = 3'h0
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic        rx_valid,
    output logic        rx_ready,
    input  logic        rx_sop,
    input  logic        rx_eop,
    input  logic [31:0] rx_data,

    output logic        tx_valid,
    input  logic        tx_ready,
    output logic        tx_sop,
    output logic        tx_eop,
    output logic [31:0] tx_data,

    // Read-only visibility into the internal Type 0 configuration state.
    output logic        cfg_memory_enable,
    output logic [31:0] cfg_bar0_base,
    output logic [31:0] cfg_bar0_mask,
    output logic [15:0] cfg_completer_id,

    input  logic        fc_update_valid,
    input  logic [7:0]  fc_update_cplh,
    input  logic [11:0] fc_update_cpld,

    output logic        error_valid,
    output logic [3:0]  error_code,
    output logic [7:0]  credit_cplh,
    output logic [11:0] credit_cpld
);

    localparam int BUF_DEPTH = MAX_LEN_DW + 3;
    localparam int MEM_DWORDS = 64; // 256-byte internal target memory
    localparam logic [6:0] BUF_DEPTH_COUNT = BUF_DEPTH[6:0];
    localparam logic [9:0] MAX_LEN_COUNT = MAX_LEN_DW[9:0];

    localparam logic [2:0] FMT_READ  = 3'b000;
    localparam logic [2:0] FMT_WRITE = 3'b010;
    localparam logic [2:0] FMT_CPLD  = 3'b010;
    localparam logic [4:0] TYPE_MEM  = 5'b00000;
    localparam logic [4:0] TYPE_CFG0 = 5'b00100;
    localparam logic [4:0] TYPE_CPL  = 5'b01010;

    localparam logic [3:0] ERR_FRAMING     = 4'd1;
    localparam logic [3:0] ERR_OVERFLOW    = 4'd2;
    localparam logic [3:0] ERR_MALFORMED   = 4'd3;
    localparam logic [3:0] ERR_UNSUPPORTED = 4'd4;
    localparam logic [3:0] ERR_BAR_MISS    = 4'd5;
    localparam logic [3:0] ERR_MEM_DISABLE = 4'd6;
    localparam logic [3:0] ERR_BYTE_ENABLE = 4'd7;

    typedef enum logic [2:0] {
        RX, DROP, DECODE, COMMIT_WRITE, CFG_WRITE, WAIT_CREDIT, TX
    } state_t;
    state_t state;

    logic [31:0] rx_buf [0:BUF_DEPTH-1];
    logic [31:0] mem [0:MEM_DWORDS-1];
    logic [6:0]  rx_count;
    logic [6:0]  tx_index;
    logic [5:0]  commit_index;

    logic [9:0]  cpl_len;
    logic [15:0] cpl_requester_id;
    logic [7:0]  cpl_tag;
    logic [6:0]  cpl_lower_addr;
    logic [5:0]  cpl_mem_index;
    logic [5:0]  tx_mem_index;
    logic [31:0] cpl_cfg_data;
    logic        cpl_is_cfg;
    logic [11:0] cpl_data_credits;

    logic cfg_bus_master_enable;

    // UpdateFC inputs carry cumulative credit limits. Consumption counters
    // track this endpoint's transmitter usage; subtraction gives available
    // credits with the protocol's modular counter behavior.
    logic [7:0]  cplh_limit;
    logic [7:0]  cplh_consumed;
    logic [11:0] cpld_limit;
    logic [11:0] cpld_consumed;

    logic [2:0]  req_fmt;
    logic [4:0]  req_type;
    logic [9:0]  req_len;
    logic [31:0] req_addr;
    logic [31:0] req_last_addr;
    logic [5:0]  req_mem_index;
    logic        req_is_mrd;
    logic        req_is_mwr;
    logic        req_is_cfg_rd;
    logic        req_is_cfg_wr;
    logic        req_is_mem;
    logic        req_is_cfg;
    logic        req_cfg_route_hit;
    logic        req_bar_hit;
    logic        tx_consume;

    assign credit_cplh      = cplh_limit - cplh_consumed;
    assign credit_cpld      = cpld_limit - cpld_consumed;
    assign cfg_bar0_mask    = 32'hffff_ff00;
    assign cfg_completer_id = {CFG_BUS, CFG_DEVICE, CFG_FUNCTION};

    function automatic logic [31:0] read_config(input logic [5:0] reg_num);
        begin
            case (reg_num)
                6'h00: read_config = {DEVICE_ID, VENDOR_ID};
                6'h01: read_config = {16'h0000, 13'b0,
                                      cfg_bus_master_enable,
                                      cfg_memory_enable, 1'b0};
                6'h02: read_config = {CLASS_CODE, REVISION_ID};
                6'h03: read_config = 32'h0000_0000; // BIST/Header/Latency/CLS
                6'h04: read_config = cfg_bar0_base;
                default: read_config = 32'h0000_0000;
            endcase
        end
    endfunction

    always_comb begin
        req_fmt       = rx_buf[0][31:29];
        req_type      = rx_buf[0][28:24];
        req_len       = rx_buf[0][9:0];
        req_addr      = rx_buf[2];
        req_last_addr = req_addr + ({22'b0, req_len} << 2) - 32'd1;
        req_mem_index = req_addr[7:2] - cfg_bar0_base[7:2];
        req_is_mrd    = (req_fmt == FMT_READ) && (req_type == TYPE_MEM);
        req_is_mwr    = (req_fmt == FMT_WRITE) && (req_type == TYPE_MEM);
        req_is_cfg_rd = (req_fmt == FMT_READ) && (req_type == TYPE_CFG0);
        req_is_cfg_wr = (req_fmt == FMT_WRITE) && (req_type == TYPE_CFG0);
        req_is_mem    = req_is_mrd || req_is_mwr;
        req_is_cfg    = req_is_cfg_rd || req_is_cfg_wr;
        req_cfg_route_hit = (rx_buf[2][31:16] ==
                             {CFG_BUS, CFG_DEVICE, CFG_FUNCTION});
        req_bar_hit   = (((req_addr & cfg_bar0_mask) ==
                          (cfg_bar0_base & cfg_bar0_mask)) &&
                         ((req_last_addr & cfg_bar0_mask) ==
                          (cfg_bar0_base & cfg_bar0_mask)));

        rx_ready = rst_n && ((state == RX) || (state == DROP));
        tx_valid = rst_n && (state == TX);
        tx_sop   = (tx_index == 0);
        tx_eop   = (tx_index == (cpl_len[6:0] + 7'd2));
        tx_data  = 32'b0;
        tx_mem_index = cpl_mem_index + tx_index[5:0] - 6'd3;
        cpl_data_credits = ({2'b0, cpl_len} + 12'd3) >> 2;

        if (tx_index == 0) begin
            tx_data[31:29] = FMT_CPLD;
            tx_data[28:24] = TYPE_CPL;
            tx_data[9:0]   = cpl_len;
        end else if (tx_index == 1) begin
            tx_data[31:16] = cfg_completer_id;
            tx_data[15:13] = 3'b000; // Successful Completion
            tx_data[11:0]  = {cpl_len, 2'b00};
        end else if (tx_index == 2) begin
            tx_data[31:16] = cpl_requester_id;
            tx_data[15:8]  = cpl_tag;
            tx_data[6:0]   = cpl_lower_addr;
        end else if (cpl_is_cfg) begin
            tx_data = cpl_cfg_data;
        end else begin
            tx_data = mem[tx_mem_index];
        end

        tx_consume = tx_valid && tx_ready && (tx_index == 0);
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state                <= RX;
            rx_count             <= 0;
            tx_index             <= 0;
            cpl_len              <= 0;
            cpl_requester_id     <= 0;
            cpl_tag              <= 0;
            cpl_lower_addr       <= 0;
            cpl_mem_index        <= 0;
            cpl_cfg_data         <= 0;
            cpl_is_cfg           <= 1'b0;
            commit_index         <= 0;
            cfg_memory_enable    <= 1'b0;
            cfg_bus_master_enable<= 1'b0;
            cfg_bar0_base        <= 32'h0000_0000;
            cplh_limit           <= CPLH_INIT[7:0];
            cpld_limit           <= CPLD_INIT[11:0];
            cplh_consumed        <= 0;
            cpld_consumed        <= 0;
            error_valid          <= 1'b0;
            error_code           <= 0;
        end else begin
            error_valid <= 1'b0;
            error_code  <= 0;

            // UpdateFC supplies new cumulative limits. Consumption is tracked
            // independently, so simultaneous updates and TX consumption do
            // not overwrite one another.
            if (fc_update_valid) begin
                cplh_limit <= fc_update_cplh;
                cpld_limit <= fc_update_cpld;
            end
            if (tx_consume) begin
                cplh_consumed <= cplh_consumed + 8'd1;
                cpld_consumed <= cpld_consumed + cpl_data_credits;
            end

            case (state)
                RX: begin
                    if (rx_valid && rx_ready) begin
                        if (rx_sop) begin
                            if (rx_count != 0) begin
                                error_valid <= 1'b1;
                                error_code  <= ERR_FRAMING;
                            end
                            rx_buf[0] <= rx_data;
                            rx_count  <= 1;
                            if (rx_eop)
                                state <= DECODE;
                        end else if (rx_count == 0) begin
                            error_valid <= 1'b1;
                            error_code  <= ERR_FRAMING;
                        end else if (rx_count >= BUF_DEPTH_COUNT) begin
                            error_valid <= 1'b1;
                            error_code  <= ERR_OVERFLOW;
                            if (rx_eop) begin
                                rx_count <= 0;
                                state    <= RX;
                            end else begin
                                state    <= DROP;
                            end
                        end else begin
                            rx_buf[rx_count[5:0]] <= rx_data;
                            rx_count <= rx_count + 1'b1;
                            if (rx_eop)
                                state <= DECODE;
                        end
                    end
                end

                DROP: begin
                    // Drain an oversized packet without writing past rx_buf.
                    if (rx_valid && rx_ready && rx_eop) begin
                        rx_count <= 0;
                        state    <= RX;
                    end
                end

                DECODE: begin
                    if (!req_is_mem && !req_is_cfg) begin
                        error_valid <= 1'b1;
                        error_code  <= ERR_UNSUPPORTED;
                        rx_count    <= 0;
                        state       <= RX;
                    end else if (req_is_cfg &&
                                 (!req_cfg_route_hit ||
                                  (rx_buf[2][11:8] != 0))) begin
                        // Only this single BDF and the legacy 256-byte space
                        // are modeled. Unsupported routes are silently dropped
                        // at the TLP interface apart from the local error pulse.
                        error_valid <= 1'b1;
                        error_code  <= ERR_UNSUPPORTED;
                        rx_count    <= 0;
                        state       <= RX;
                    end else if ((req_len == 0) || (rx_count < 3) ||
                                 (req_is_mem &&
                                  ((req_len > MAX_LEN_COUNT) ||
                                   (req_addr[1:0] != 0) ||
                                   (req_is_mrd && (rx_count != 3)) ||
                                   (req_is_mwr &&
                                    (rx_count != (req_len[6:0] + 7'd3))))) ||
                                 (req_is_cfg &&
                                  ((req_len != 1) || (req_addr[1:0] != 0) ||
                                   (req_is_cfg_rd && (rx_count != 3)) ||
                                   (req_is_cfg_wr && (rx_count != 4))))) begin
                        error_valid <= 1'b1;
                        error_code  <= ERR_MALFORMED;
                        rx_count    <= 0;
                        state       <= RX;
                    end else if ((req_is_mem &&
                                  ((rx_buf[1][3:0] != 4'hf) ||
                                   ((req_len == 1) &&
                                    (rx_buf[1][7:4] != 4'h0)) ||
                                   ((req_len > 1) &&
                                    (rx_buf[1][7:4] != 4'hf)))) ||
                                 (req_is_cfg &&
                                  ((rx_buf[1][7:4] != 4'h0) ||
                                   (req_is_cfg_rd &&
                                    (rx_buf[1][3:0] == 4'h0))))) begin
                        error_valid <= 1'b1;
                        error_code  <= ERR_BYTE_ENABLE;
                        rx_count    <= 0;
                        state       <= RX;
                    end else if (req_is_mem && !cfg_memory_enable) begin
                        error_valid <= 1'b1;
                        error_code  <= ERR_MEM_DISABLE;
                        rx_count    <= 0;
                        state       <= RX;
                    end else if (req_is_mem && !req_bar_hit) begin
                        error_valid <= 1'b1;
                        error_code  <= ERR_BAR_MISS;
                        rx_count    <= 0;
                        state       <= RX;
                    end else if (req_is_mwr) begin
                        // Commit one DWORD per cycle after the complete packet
                        // has passed validation. This avoids a variable-indexed
                        // multi-write memory and its large decoder/mux logic.
                        commit_index <= 0;
                        state        <= COMMIT_WRITE;
                    end else if (req_is_cfg_wr) begin
                        state <= CFG_WRITE;
                    end else begin
                        cpl_len          <= req_is_cfg_rd ? 10'd1 : req_len;
                        cpl_requester_id <= rx_buf[1][31:16];
                        cpl_tag          <= rx_buf[1][15:8];
                        cpl_lower_addr   <= req_is_cfg_rd ?
                                            7'd0 : {req_addr[6:2], 2'b00};
                        cpl_mem_index    <= req_mem_index;
                        cpl_cfg_data     <= read_config(rx_buf[2][7:2]);
                        cpl_is_cfg       <= req_is_cfg_rd;
                        tx_index         <= 0;
                        state            <= WAIT_CREDIT;
                    end
                end

                COMMIT_WRITE: begin
                    mem[req_mem_index + commit_index] <=
                        rx_buf[commit_index + 6'd3];
                    if (commit_index == (req_len[5:0] - 6'd1)) begin
                        rx_count <= 0;
                        state    <= RX;
                    end else begin
                        commit_index <= commit_index + 6'd1;
                    end
                end

                CFG_WRITE: begin
                    // Writes are posted. Only implemented writable bits change;
                    // read-only and unimplemented registers ignore writes.
                    case (rx_buf[2][7:2])
                        6'h01: begin
                            if (rx_buf[1][0]) begin
                                cfg_memory_enable     <= rx_buf[3][1];
                                cfg_bus_master_enable <= rx_buf[3][2];
                            end
                        end
                        6'h04: begin
                            // Low eight bits are hardwired zero for a 256-byte
                            // naturally aligned, 32-bit, non-prefetchable BAR.
                            if (rx_buf[1][1])
                                cfg_bar0_base[15:8] <= rx_buf[3][15:8];
                            if (rx_buf[1][2])
                                cfg_bar0_base[23:16] <= rx_buf[3][23:16];
                            if (rx_buf[1][3])
                                cfg_bar0_base[31:24] <= rx_buf[3][31:24];
                        end
                        default: begin
                            // Read-only or unimplemented register: no state change.
                        end
                    endcase
                    rx_count <= 0;
                    state    <= RX;
                end

                WAIT_CREDIT: begin
                    // One completion header credit and ceil(length/4) data
                    // credits are reserved when the first TX beat is accepted.
                    if ((credit_cplh >= 1) &&
                        (credit_cpld >= cpl_data_credits))
                        state <= TX;
                end

                TX: begin
                    if (tx_valid && tx_ready) begin
                        if (tx_eop) begin
                            tx_index <= 0;
                            rx_count <= 0;
                            state    <= RX;
                        end else begin
                            tx_index <= tx_index + 1'b1;
                        end
                    end
                end

                default: begin
                    state    <= RX;
                    rx_count <= 0;
                end
            endcase
        end
    end

endmodule

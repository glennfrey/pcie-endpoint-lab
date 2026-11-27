// Educational PCIe transaction-layer endpoint model.
// Supports aligned 3DW Memory Read and Memory Write requests and CplD responses.
// This is NOT a complete or PCI-SIG-compliant PCIe controller.
module pcie_ep_top #(
    parameter int MAX_LEN_DW = 32,
    parameter int CPLH_INIT  = 2,
    parameter int CPLD_INIT  = 128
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

    input  logic        cfg_memory_enable,
    input  logic [31:0] cfg_bar0_base,
    input  logic [31:0] cfg_bar0_mask,
    input  logic [15:0] cfg_completer_id,

    input  logic        fc_update_valid,
    input  logic [7:0]  fc_update_cplh,
    input  logic [15:0] fc_update_cpld,

    output logic        error_valid,
    output logic [3:0]  error_code,
    output logic [7:0]  credit_cplh,
    output logic [15:0] credit_cpld
);

    localparam int BUF_DEPTH = MAX_LEN_DW + 3;
    localparam int MEM_DWORDS = 64; // 256-byte internal target memory

    localparam logic [2:0] FMT_MRD  = 3'b000;
    localparam logic [2:0] FMT_MWR  = 3'b010;
    localparam logic [2:0] FMT_CPLD = 3'b010;
    localparam logic [4:0] TYPE_MEM = 5'b00000;
    localparam logic [4:0] TYPE_CPL = 5'b01010;

    localparam logic [3:0] ERR_FRAMING     = 4'd1;
    localparam logic [3:0] ERR_OVERFLOW    = 4'd2;
    localparam logic [3:0] ERR_MALFORMED   = 4'd3;
    localparam logic [3:0] ERR_UNSUPPORTED = 4'd4;
    localparam logic [3:0] ERR_BAR_MISS    = 4'd5;
    localparam logic [3:0] ERR_MEM_DISABLE = 4'd6;
    localparam logic [3:0] ERR_BYTE_ENABLE = 4'd7;

    typedef enum logic [2:0] {RX, DROP, DECODE, WAIT_CREDIT, TX} state_t;
    state_t state;

    logic [31:0] rx_buf [0:BUF_DEPTH-1];
    logic [31:0] mem [0:MEM_DWORDS-1];
    logic [6:0]  rx_count;
    logic [6:0]  tx_index;

    logic [9:0]  cpl_len;
    logic [15:0] cpl_requester_id;
    logic [7:0]  cpl_tag;
    logic [6:0]  cpl_lower_addr;
    logic [5:0]  cpl_mem_index;

    logic [2:0]  req_fmt;
    logic [4:0]  req_type;
    logic [9:0]  req_len;
    logic [31:0] req_addr;
    logic [31:0] req_last_addr;
    logic [31:0] req_offset;
    logic        req_is_mrd;
    logic        req_is_mwr;
    logic        req_bar_hit;
    logic        tx_consume;

    integer i;

    always_comb begin
        req_fmt       = rx_buf[0][31:29];
        req_type      = rx_buf[0][28:24];
        req_len       = rx_buf[0][9:0];
        req_addr      = rx_buf[2];
        req_last_addr = req_addr + ((req_len - 1'b1) << 2);
        req_offset    = req_addr - cfg_bar0_base;
        req_is_mrd    = (req_fmt == FMT_MRD) && (req_type == TYPE_MEM);
        req_is_mwr    = (req_fmt == FMT_MWR) && (req_type == TYPE_MEM);
        req_bar_hit   = (((req_addr & cfg_bar0_mask) ==
                          (cfg_bar0_base & cfg_bar0_mask)) &&
                         ((req_last_addr & cfg_bar0_mask) ==
                          (cfg_bar0_base & cfg_bar0_mask)));

        rx_ready = (state == RX) || (state == DROP);
        tx_valid = (state == TX);
        tx_sop   = (tx_index == 0);
        tx_eop   = (tx_index == (cpl_len + 2));
        tx_data  = 32'b0;

        if (tx_index == 0) begin
            tx_data[31:29] = FMT_CPLD;
            tx_data[28:24] = TYPE_CPL;
            tx_data[9:0]   = cpl_len;
        end else if (tx_index == 1) begin
            tx_data[31:16] = cfg_completer_id;
            tx_data[15:13] = 3'b000; // Successful Completion
            tx_data[11:0]  = cpl_len << 2;
        end else if (tx_index == 2) begin
            tx_data[31:16] = cpl_requester_id;
            tx_data[15:8]  = cpl_tag;
            tx_data[6:0]   = cpl_lower_addr;
        end else begin
            tx_data = mem[cpl_mem_index + (tx_index - 3)];
        end

        tx_consume = tx_valid && tx_ready && (tx_index == 0);
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state           <= RX;
            rx_count        <= 0;
            tx_index        <= 0;
            cpl_len         <= 0;
            cpl_requester_id<= 0;
            cpl_tag         <= 0;
            cpl_lower_addr  <= 0;
            cpl_mem_index   <= 0;
            credit_cplh     <= CPLH_INIT;
            credit_cpld     <= CPLD_INIT;
            error_valid     <= 1'b0;
            error_code      <= 0;
        end else begin
            error_valid <= 1'b0;
            error_code  <= 0;

            // Credit return and consumption are handled together so that a
            // simultaneous update cannot be accidentally overwritten.
            case ({fc_update_valid, tx_consume})
                2'b10: begin
                    credit_cplh <= credit_cplh + fc_update_cplh;
                    credit_cpld <= credit_cpld + fc_update_cpld;
                end
                2'b01: begin
                    credit_cplh <= credit_cplh - 1'b1;
                    credit_cpld <= credit_cpld - cpl_len;
                end
                2'b11: begin
                    credit_cplh <= credit_cplh + fc_update_cplh - 1'b1;
                    credit_cpld <= credit_cpld + fc_update_cpld - cpl_len;
                end
                default: begin end
            endcase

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
                        end else if (rx_count >= BUF_DEPTH) begin
                            error_valid <= 1'b1;
                            error_code  <= ERR_OVERFLOW;
                            if (rx_eop) begin
                                rx_count <= 0;
                                state    <= RX;
                            end else begin
                                state    <= DROP;
                            end
                        end else begin
                            rx_buf[rx_count] <= rx_data;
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
                    if (!req_is_mrd && !req_is_mwr) begin
                        error_valid <= 1'b1;
                        error_code  <= ERR_UNSUPPORTED;
                        rx_count    <= 0;
                        state       <= RX;
                    end else if ((req_len == 0) || (req_len > MAX_LEN_DW) ||
                                 (req_addr[1:0] != 0) ||
                                 (rx_count < 3) ||
                                 (req_is_mrd && (rx_count != 3)) ||
                                 (req_is_mwr && (rx_count != (req_len + 3)))) begin
                        error_valid <= 1'b1;
                        error_code  <= ERR_MALFORMED;
                        rx_count    <= 0;
                        state       <= RX;
                    end else if ((rx_buf[1][3:0] != 4'hf) ||
                                 ((req_len > 1) && (rx_buf[1][7:4] != 4'hf))) begin
                        error_valid <= 1'b1;
                        error_code  <= ERR_BYTE_ENABLE;
                        rx_count    <= 0;
                        state       <= RX;
                    end else if (!cfg_memory_enable) begin
                        error_valid <= 1'b1;
                        error_code  <= ERR_MEM_DISABLE;
                        rx_count    <= 0;
                        state       <= RX;
                    end else if (!req_bar_hit) begin
                        error_valid <= 1'b1;
                        error_code  <= ERR_BAR_MISS;
                        rx_count    <= 0;
                        state       <= RX;
                    end else if (req_is_mwr) begin
                        for (i = 0; i < MAX_LEN_DW; i = i + 1) begin
                            if (i < req_len)
                                mem[req_offset[7:2] + i] <= rx_buf[i+3];
                        end
                        rx_count <= 0;
                        state    <= RX;
                    end else begin
                        cpl_len          <= req_len;
                        cpl_requester_id <= rx_buf[1][31:16];
                        cpl_tag          <= rx_buf[1][15:8];
                        cpl_lower_addr   <= {req_addr[6:2], 2'b00};
                        cpl_mem_index    <= req_offset[7:2];
                        tx_index         <= 0;
                        state            <= WAIT_CREDIT;
                    end
                end

                WAIT_CREDIT: begin
                    // Completion credits are reserved before asserting tx_valid.
                    if ((credit_cplh >= 1) && (credit_cpld >= cpl_len))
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

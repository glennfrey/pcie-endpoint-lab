// Educational PCIe Gen1 x1 PCS with 8b/10b, TLP framing and abstract LTSSM.
// One 10-bit code group is transferred per clock. Serial bit slipping, CDR,
// physical DLLPs, SKP scheduling and electrical behavior are outside scope.
// The 80-entry RX FIFO holds one maximum 67-halfword Phase 2 link frame.
module pcie_pcs (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        enable,
    input  logic        retrain,

    input  logic        rx_code_valid,
    input  logic [9:0]  rx_code,
    output logic        tx_code_valid,
    output logic [9:0]  tx_code,

    input  logic        dl_tx_valid,
    output logic        dl_tx_ready,
    input  logic        dl_tx_eop,
    input  logic [15:0] dl_tx_data,

    output logic        dl_rx_valid,
    input  logic        dl_rx_ready,
    output logic        dl_rx_sop,
    output logic        dl_rx_eop,
    output logic [15:0] dl_rx_data,

    output logic        link_up,
    output logic [2:0]  ltssm_state,
    output logic        rx_aligned,
    output logic [7:0]  rx_link_number,
    output logic [4:0]  rx_lane_number,
    output logic [31:0] ts1_sent_count,
    output logic [31:0] ts2_sent_count,
    output logic [31:0] code_error_count,
    output logic [31:0] disparity_error_count,
    output logic [31:0] framing_error_count,
    output logic [31:0] rx_overflow_count,
    output logic [31:0] tx_underflow_count
);

    localparam logic [7:0] K28_5 = 8'hbc; // COM
    localparam logic [7:0] K27_7 = 8'hfb; // STP
    localparam logic [7:0] K29_7 = 8'hfd; // END
    localparam logic [7:0] D10_2 = 8'h4a; // TS1 identifier
    localparam logic [7:0] D5_2  = 8'h45; // TS2 identifier

    localparam logic [2:0] LTSSM_DETECT    = 3'd0;
    localparam logic [2:0] LTSSM_POLLING   = 3'd1;
    localparam logic [2:0] LTSSM_CONFIG    = 3'd2;
    localparam logic [2:0] LTSSM_L0        = 3'd3;
    localparam logic [2:0] LTSSM_RECOVERY  = 3'd4;

    localparam logic [1:0] TX_IDLE = 2'd0;
    localparam logic [1:0] TX_LO   = 2'd1;
    localparam logic [1:0] TX_HI   = 2'd2;
    localparam logic [1:0] TX_END  = 2'd3;

    logic [2:0] state;
    logic [1:0] tx_state;
    logic [4:0] ts_tx_pos;
    logic [2:0] ts1_rx_count, ts2_rx_count;
    logic [15:0] tx_half;
    logic tx_half_eop;

    logic [7:0] enc_data;
    logic enc_k;
    logic [9:0] enc_code;
    logic enc_rd;
    logic enc_invalid_k;

    logic [7:0] dec_data;
    logic dec_k;
    logic dec_invalid, dec_disparity;
    logic dec_rd;
    logic dec_symbol_valid;
    logic dec_com;
    logic dec_error;

    logic [4:0] ts_rx_pos;
    logic [7:0] ts_rx_id;
    logic ts_rx_valid;
    logic ts1_received, ts2_received;

    logic rx_in_packet;
    logic rx_have_low;
    logic [7:0] rx_low_byte;
    logic pending_valid;
    logic pending_sop;
    logic [15:0] pending_half;
    logic drop_packet;

    logic [15:0] fifo_mem [0:79];
    logic fifo_sop_mem [0:79];
    logic fifo_eop_mem [0:79];
    logic [6:0] fifo_wr_ptr, fifo_rd_ptr;
    logic [6:0] fifo_count;
    logic fifo_pop, fifo_space;
    logic fifo_push_req, fifo_push, fifo_overflow;
    logic [15:0] fifo_push_data;
    logic fifo_push_sop;
    logic fifo_push_eop;
    logic rx_complete_half, rx_end;

    assign ltssm_state = state;
    assign link_up = (state == LTSSM_L0);
    assign tx_code_valid = rst_n && enable;
    assign tx_code = enc_code;

    assign dec_symbol_valid = rx_code_valid && rx_aligned &&
                              !dec_invalid && !dec_disparity;
    assign dec_com = rx_code_valid && !dec_invalid && !dec_disparity &&
                     dec_k && (dec_data == K28_5);
    assign dec_error = rx_code_valid && (dec_invalid || dec_disparity);

    assign ts1_received = dec_symbol_valid && !dec_com && ts_rx_valid &&
                          (ts_rx_pos == 5'd15) && (ts_rx_id == D10_2) &&
                          (dec_data == D10_2);
    assign ts2_received = dec_symbol_valid && !dec_com && ts_rx_valid &&
                          (ts_rx_pos == 5'd15) && (ts_rx_id == D5_2) &&
                          (dec_data == D5_2);

    assign dl_rx_valid = (fifo_count != 0);
    assign dl_rx_data = fifo_mem[fifo_rd_ptr];
    assign dl_rx_sop = fifo_sop_mem[fifo_rd_ptr];
    assign dl_rx_eop = fifo_eop_mem[fifo_rd_ptr];
    assign fifo_pop = dl_rx_valid && dl_rx_ready;
    assign fifo_space = (fifo_count < 7'd80) || fifo_pop;

    assign rx_complete_half = (state == LTSSM_L0) && rx_in_packet &&
                              dec_symbol_valid && !dec_k && rx_have_low;
    assign rx_end = (state == LTSSM_L0) && rx_in_packet &&
                    dec_symbol_valid && dec_k && (dec_data == K29_7);
    assign fifo_push_req = !drop_packet && pending_valid &&
                           (rx_complete_half || rx_end);
    assign fifo_push = fifo_push_req && fifo_space;
    assign fifo_overflow = fifo_push_req && !fifo_space;
    assign fifo_push_data = pending_half;
    assign fifo_push_sop = pending_sop;
    assign fifo_push_eop = rx_end;

    always_comb begin
        enc_data = 8'h00;
        enc_k = 1'b0;
        dl_tx_ready = 1'b0;

        case (state)
            LTSSM_POLLING, LTSSM_RECOVERY: begin
                case (ts_tx_pos)
                    5'd0: begin enc_data = K28_5; enc_k = 1'b1; end
                    5'd1: enc_data = 8'h00;       // Link number 0
                    5'd2: enc_data = 8'h00;       // Lane number 0
                    5'd3: enc_data = 8'h03;       // Educational N_FTS
                    5'd4: enc_data = 8'h01;       // Gen1 rate identifier
                    5'd5: enc_data = 8'h00;       // Training control
                    default: enc_data = D10_2;
                endcase
            end
            LTSSM_CONFIG: begin
                case (ts_tx_pos)
                    5'd0: begin enc_data = K28_5; enc_k = 1'b1; end
                    5'd1: enc_data = 8'h00;
                    5'd2: enc_data = 8'h00;
                    5'd3: enc_data = 8'h03;
                    5'd4: enc_data = 8'h01;
                    5'd5: enc_data = 8'h00;
                    default: enc_data = D5_2;
                endcase
            end
            LTSSM_L0: begin
                case (tx_state)
                    TX_IDLE: begin
                        dl_tx_ready = 1'b1;
                        if (dl_tx_valid) begin
                            enc_data = K27_7;
                            enc_k = 1'b1;
                        end
                    end
                    TX_LO: enc_data = tx_half[7:0];
                    TX_HI: begin
                        enc_data = tx_half[15:8];
                        dl_tx_ready = !tx_half_eop;
                    end
                    default: begin
                        enc_data = K29_7;
                        enc_k = 1'b1;
                    end
                endcase
            end
            default: enc_data = 8'h00;
        endcase
    end

    pcie_8b10b_encoder encoder (
        .clk(clk), .reset(!rst_n), .enable(tx_code_valid),
        .data_in(enc_data), .k_in(enc_k), .code_out(enc_code),
        .rd_out(enc_rd), .invalid_k(enc_invalid_k)
    );

    pcie_8b10b_decoder decoder (
        .clk(clk), .reset(!rst_n), .enable(rx_code_valid && enable),
        .rx_code(rx_code), .data_out(dec_data), .k_out(dec_k),
        .code_invalid(dec_invalid), .disparity_error(dec_disparity),
        .rd_out(dec_rd)
    );

    // Abstract LTSSM: four complete matching ordered sets cause each forward
    // transition. This is not a timed, multi-lane or specification-complete
    // PCIe Link Training and Status State Machine.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= LTSSM_DETECT;
            ts1_rx_count <= 0;
            ts2_rx_count <= 0;
        end else if (!enable) begin
            state <= LTSSM_DETECT;
            ts1_rx_count <= 0;
            ts2_rx_count <= 0;
        end else begin
            case (state)
                LTSSM_DETECT: begin
                    state <= LTSSM_POLLING;
                    ts1_rx_count <= 0;
                    ts2_rx_count <= 0;
                end
                LTSSM_POLLING: begin
                    if (ts1_received) begin
                        if (ts1_rx_count == 3'd3) begin
                            state <= LTSSM_CONFIG;
                            ts1_rx_count <= 0;
                        end else begin
                            ts1_rx_count <= ts1_rx_count + 1'b1;
                        end
                    end
                end
                LTSSM_CONFIG: begin
                    if (ts2_received) begin
                        if (ts2_rx_count == 3'd3) begin
                            state <= LTSSM_L0;
                            ts2_rx_count <= 0;
                        end else begin
                            ts2_rx_count <= ts2_rx_count + 1'b1;
                        end
                    end
                end
                LTSSM_L0: begin
                    if (retrain || dec_error || ts1_received) begin
                        state <= LTSSM_RECOVERY;
                        ts1_rx_count <= 0;
                    end
                end
                LTSSM_RECOVERY: begin
                    if (!enable) begin
                        state <= LTSSM_DETECT;
                    end else if (ts1_received) begin
                        if (ts1_rx_count == 3'd3) begin
                            state <= LTSSM_L0;
                            ts1_rx_count <= 0;
                        end else begin
                            ts1_rx_count <= ts1_rx_count + 1'b1;
                        end
                    end
                end
                default: state <= LTSSM_DETECT;
            endcase
        end
    end

    // Training-sequence transmitter.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ts_tx_pos <= 0;
            ts1_sent_count <= 0;
            ts2_sent_count <= 0;
        end else if (!enable) begin
            ts_tx_pos <= 0;
        end else if (tx_code_valid) begin
            if ((state == LTSSM_POLLING) || (state == LTSSM_CONFIG) ||
                (state == LTSSM_RECOVERY)) begin
                if (ts_tx_pos == 5'd15) begin
                    ts_tx_pos <= 0;
                    if (state == LTSSM_CONFIG)
                        ts2_sent_count <= ts2_sent_count + 1'b1;
                    else
                        ts1_sent_count <= ts1_sent_count + 1'b1;
                end else begin
                    ts_tx_pos <= ts_tx_pos + 1'b1;
                end
            end else begin
                ts_tx_pos <= 0;
            end
        end
    end

    // Packet serializer. A non-final halfword must be available while the
    // current high byte is sent; otherwise the educational frame is terminated
    // and an underflow is reported.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_state <= TX_IDLE;
            tx_half <= 0;
            tx_half_eop <= 1'b0;
            tx_underflow_count <= 0;
        end else if ((state != LTSSM_L0) || !enable) begin
            tx_state <= TX_IDLE;
            tx_half_eop <= 1'b0;
        end else begin
            case (tx_state)
                TX_IDLE: begin
                    if (dl_tx_valid && dl_tx_ready) begin
                        tx_half <= dl_tx_data;
                        tx_half_eop <= dl_tx_eop;
                        tx_state <= TX_LO;
                    end
                end
                TX_LO: tx_state <= TX_HI;
                TX_HI: begin
                    if (tx_half_eop) begin
                        tx_state <= TX_END;
                    end else if (dl_tx_valid && dl_tx_ready) begin
                        tx_half <= dl_tx_data;
                        tx_half_eop <= dl_tx_eop;
                        tx_state <= TX_LO;
                    end else begin
                        tx_underflow_count <= tx_underflow_count + 1'b1;
                        tx_state <= TX_END;
                    end
                end
                default: tx_state <= TX_IDLE;
            endcase
        end
    end

    // COM acquisition and TS1/TS2 recognition. A COM restarts the training
    // parser even if an earlier candidate was malformed.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_aligned <= 1'b0;
            ts_rx_pos <= 0;
            ts_rx_id <= 0;
            ts_rx_valid <= 1'b0;
            rx_link_number <= 0;
            rx_lane_number <= 0;
            code_error_count <= 0;
            disparity_error_count <= 0;
        end else if (!enable || retrain) begin
            rx_aligned <= 1'b0;
            ts_rx_pos <= 0;
            ts_rx_valid <= 1'b0;
        end else begin
            if (rx_code_valid && dec_invalid)
                code_error_count <= code_error_count + 1'b1;
            if (rx_code_valid && dec_disparity)
                disparity_error_count <= disparity_error_count + 1'b1;

            if (!rx_aligned) begin
                if (dec_com) begin
                    rx_aligned <= 1'b1;
                    ts_rx_pos <= 5'd1;
                    ts_rx_valid <= 1'b1;
                end
            end else if (dec_error) begin
                rx_aligned <= 1'b0;
                ts_rx_pos <= 0;
                ts_rx_valid <= 1'b0;
            end else if (rx_code_valid) begin
                if (dec_com) begin
                    ts_rx_pos <= 5'd1;
                    ts_rx_valid <= 1'b1;
                end else if ((ts_rx_pos != 0) && (ts_rx_pos <= 5'd15)) begin
                    case (ts_rx_pos)
                        5'd1: rx_link_number <= dec_data;
                        5'd2: rx_lane_number <= dec_data[4:0];
                        5'd4: begin
                            if (!dec_data[0])
                                ts_rx_valid <= 1'b0;
                        end
                        5'd6: begin
                            if ((dec_data == D10_2) || (dec_data == D5_2))
                                ts_rx_id <= dec_data;
                            else
                                ts_rx_valid <= 1'b0;
                        end
                        default: begin
                            if ((ts_rx_pos >= 5'd7) && (dec_data != ts_rx_id))
                                ts_rx_valid <= 1'b0;
                        end
                    endcase
                    if (ts_rx_pos == 5'd15) begin
                        ts_rx_pos <= 0;
                        ts_rx_valid <= 1'b0;
                    end else begin
                        ts_rx_pos <= ts_rx_pos + 1'b1;
                    end
                end
            end
        end
    end

    // Receive packet parser and one-halfword delayed EOP marking.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_in_packet <= 1'b0;
            rx_have_low <= 1'b0;
            rx_low_byte <= 0;
            pending_valid <= 1'b0;
            pending_sop <= 1'b0;
            pending_half <= 0;
            drop_packet <= 1'b0;
            framing_error_count <= 0;
        end else if ((state != LTSSM_L0) || dec_error || retrain) begin
            rx_in_packet <= 1'b0;
            rx_have_low <= 1'b0;
            pending_valid <= 1'b0;
            pending_sop <= 1'b0;
            drop_packet <= 1'b0;
        end else if (dec_symbol_valid) begin
            if (dec_com) begin
                if (rx_in_packet)
                    framing_error_count <= framing_error_count + 1'b1;
                rx_in_packet <= 1'b0;
                rx_have_low <= 1'b0;
                pending_valid <= 1'b0;
                pending_sop <= 1'b0;
                drop_packet <= 1'b0;
            end else if (!rx_in_packet) begin
                if (dec_k && (dec_data == K27_7)) begin
                    rx_in_packet <= 1'b1;
                    rx_have_low <= 1'b0;
                    pending_valid <= 1'b0;
                    pending_sop <= 1'b1;
                    drop_packet <= 1'b0;
                end
            end else if (dec_k) begin
                if (dec_data == K29_7) begin
                    if (rx_have_low || !pending_valid)
                        framing_error_count <= framing_error_count + 1'b1;
                    rx_in_packet <= 1'b0;
                    rx_have_low <= 1'b0;
                    pending_valid <= 1'b0;
                    pending_sop <= 1'b0;
                    drop_packet <= 1'b0;
                end else begin
                    framing_error_count <= framing_error_count + 1'b1;
                    rx_in_packet <= 1'b0;
                    rx_have_low <= 1'b0;
                    pending_valid <= 1'b0;
                    pending_sop <= 1'b0;
                    drop_packet <= 1'b0;
                end
            end else if (!drop_packet) begin
                if (rx_have_low) begin
                    pending_half <= {dec_data, rx_low_byte};
                    pending_valid <= 1'b1;
                    if (pending_valid)
                        pending_sop <= 1'b0;
                    rx_have_low <= 1'b0;
                    if (fifo_overflow)
                        drop_packet <= 1'b1;
                end else begin
                    rx_low_byte <= dec_data;
                    rx_have_low <= 1'b1;
                end
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fifo_wr_ptr <= 0;
            fifo_rd_ptr <= 0;
            fifo_count <= 0;
            rx_overflow_count <= 0;
        end else if ((state != LTSSM_L0) || retrain) begin
            fifo_wr_ptr <= 0;
            fifo_rd_ptr <= 0;
            fifo_count <= 0;
        end else begin
            if (fifo_push) begin
                fifo_mem[fifo_wr_ptr] <= fifo_push_data;
                fifo_sop_mem[fifo_wr_ptr] <= fifo_push_sop;
                fifo_eop_mem[fifo_wr_ptr] <= fifo_push_eop;
                fifo_wr_ptr <= (fifo_wr_ptr == 7'd79) ? 0 : fifo_wr_ptr + 1'b1;
            end
            if (fifo_pop)
                fifo_rd_ptr <= (fifo_rd_ptr == 7'd79) ? 0 : fifo_rd_ptr + 1'b1;
            if (fifo_overflow)
                rx_overflow_count <= rx_overflow_count + 1'b1;

            case ({fifo_push, fifo_pop})
                2'b10: fifo_count <= fifo_count + 1'b1;
                2'b01: fifo_count <= fifo_count - 1'b1;
                default: fifo_count <= fifo_count;
            endcase
        end
    end

    // Keep otherwise internal codec status visible to lint without adding
    // unnecessary top-level status ports.
    logic unused_status;
    always_comb unused_status = enc_rd ^ dec_rd ^ enc_invalid_k;

endmodule

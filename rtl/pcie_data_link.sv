// Educational non-Flit PCIe Data Link reliability layer.
// The 16-bit link stream carries {4'b0, Seq[11:0]}, TLP halfwords, LCRC.
// DLLPs use an abstract, already-validated sideband interface. No DLLP CRC-16
// codec, physical ordered sets, replay timer or complete FC implementation.
module pcie_data_link #(
    parameter int MAX_TLP_DW = 32,
    parameter int RETRY_DEPTH = 4,
    parameter logic [7:0] INIT_CPLH = 8'd16,
    parameter logic [11:0] INIT_CPLD = 12'd64,
    parameter int FC_RETRY_CYCLES = 16
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        dl_up,

    output logic        tl_rx_valid,
    input  logic        tl_rx_ready,
    output logic        tl_rx_sop,
    output logic        tl_rx_eop,
    output logic [31:0] tl_rx_data,

    input  logic        tl_tx_valid,
    output logic        tl_tx_ready,
    input  logic        tl_tx_sop,
    input  logic        tl_tx_eop,
    input  logic [31:0] tl_tx_data,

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

    // Validated DLLP sideband: ACK, NAK, InitFC1-Cpl, InitFC2-Cpl, UpdateFC-Cpl.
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

    output logic        fc_update_valid,
    output logic [7:0]  fc_update_cplh,
    output logic [11:0] fc_update_cpld,
    output logic        link_active,

    output logic [11:0] next_tx_seq,
    output logic [11:0] next_rx_seq,
    output logic [4:0]  retry_occupancy,
    output logic [31:0] replay_count,
    output logic [31:0] lcrc_error_count,
    output logic [31:0] duplicate_count,
    output logic [31:0] sequence_error_count
);

    localparam int MAX_FRAME_HALF = (2 * MAX_TLP_DW) + 3;
    localparam int PTR_W = (RETRY_DEPTH <= 1) ? 1 : $clog2(RETRY_DEPTH);
    localparam int FRAME_W = $clog2(MAX_FRAME_HALF);
    localparam logic [PTR_W-1:0] LAST_PTR =
        RETRY_DEPTH[PTR_W-1:0] - 1'b1;
    localparam logic [4:0] DEPTH_COUNT = RETRY_DEPTH[4:0];
    localparam logic [15:0] FC_RETRY_COUNT =
        FC_RETRY_CYCLES[15:0] - 1'b1;
    localparam logic [FRAME_W-1:0] LAST_RX_INDEX =
        MAX_FRAME_HALF[FRAME_W-1:0] - 1'b1;

    localparam logic [2:0] DLLP_ACK = 3'd0;
    localparam logic [2:0] DLLP_NAK = 3'd1;
    localparam logic [2:0] DLLP_INIT1 = 3'd2;
    localparam logic [2:0] DLLP_INIT2 = 3'd3;
    localparam logic [2:0] DLLP_UPDATE = 3'd4;

    localparam logic [1:0] FC_INIT1 = 2'd0;
    localparam logic [1:0] FC_INIT2 = 2'd1;
    localparam logic [1:0] FC_ACTIVE = 2'd2;

    typedef enum logic [1:0] {R_RX, R_CHECK, R_FWD} rx_state_t;
    rx_state_t rx_state;

    logic [1:0] fc_state;
    logic [15:0] fc_timer;
    logic fc_req_pending;
    logic [2:0] fc_req_type;
    logic [7:0] fc_req_cplh;
    logic [11:0] fc_req_cpld;

    logic ack_pending;
    logic ack_is_nak;
    logic [11:0] ack_seq;

    // Retry storage contains complete link frames, including sequence and LCRC.
    logic [15:0] retry_mem [0:RETRY_DEPTH-1][0:MAX_FRAME_HALF-1];
    logic [FRAME_W-1:0] retry_len [0:RETRY_DEPTH-1];
    logic [PTR_W-1:0] alloc_ptr;
    logic [PTR_W-1:0] send_ptr;
    logic [PTR_W-1:0] ack_ptr;
    logic [4:0] retry_count;
    logic [4:0] send_count;
    logic [11:0] acked_seq;
    logic replay_active;

    logic cap_active;
    logic [5:0] cap_dw_index;
    logic [31:0] cap_crc;
    logic [31:0] cap_first_crc;
    logic [31:0] cap_next_crc;

    logic tx_active;
    logic [FRAME_W-1:0] tx_pos;
    logic [FRAME_W-1:0] tx_len;

    logic [15:0] rx_mem [0:MAX_FRAME_HALF-1];
    logic [FRAME_W-1:0] rx_count;
    logic [31:0] rx_crc;
    logic [31:0] rx_crc_delay1;
    logic [15:0] rx_prev_data;
    logic rx_lcrc_ok;
    logic rx_overflow;
    logic [5:0] fwd_dw_index;
    logic [5:0] fwd_dw_len;

    logic [11:0] ack_distance;
    logic [4:0] ack_amount;
    logic acknak_accept;
    logic add_packet;
    logic link_tx_done;
    logic dllp_tx_handshake;
    logic rx_is_acknak;
    logic [11:0] rx_seq_distance;

    function automatic logic [31:0] lcrc16_next(
        input logic [31:0] crc,
        input logic [15:0] data_half
    );
        logic [31:0] work;
        integer bit_index;
        begin
            work = crc ^ {data_half, 16'h0000};
            for (bit_index = 0; bit_index < 16; bit_index = bit_index + 1) begin
                if (work[31])
                    work = (work << 1) ^ 32'h04c1_1db7;
                else
                    work = work << 1;
            end
            lcrc16_next = work;
        end
    endfunction

    function automatic logic [31:0] lcrc32_next(
        input logic [31:0] crc,
        input logic [31:0] data_word
    );
        begin
            lcrc32_next = lcrc16_next(lcrc16_next(crc, data_word[31:16]),
                                      data_word[15:0]);
        end
    endfunction

    function automatic logic [PTR_W-1:0] ptr_inc(input logic [PTR_W-1:0] ptr);
        begin
            if (ptr == LAST_PTR)
                ptr_inc = '0;
            else
                ptr_inc = ptr + 1'b1;
        end
    endfunction

    function automatic logic [PTR_W-1:0] ptr_add(
        input logic [PTR_W-1:0] ptr,
        input logic [4:0] amount
    );
        logic [4:0] sum;
        begin
            sum = {{(5-PTR_W){1'b0}}, ptr} + amount;
            if (sum >= DEPTH_COUNT)
                sum = sum - DEPTH_COUNT;
            ptr_add = sum[PTR_W-1:0];
        end
    endfunction

    // Separate combinational statements avoid artificial ready/valid loops
    // in lint while retaining the intended streaming handshakes.
    assign link_active = dl_up && (fc_state == FC_ACTIVE);
    assign dllp_tx_valid = rst_n && dl_up &&
                           (ack_pending || fc_req_pending);

    always_comb begin
        if (ack_pending) begin
            dllp_tx_type = ack_is_nak ? DLLP_NAK : DLLP_ACK;
            dllp_tx_seq  = ack_seq;
            dllp_tx_cplh = 0;
            dllp_tx_cpld = 0;
        end else begin
            dllp_tx_type = fc_req_type;
            dllp_tx_seq  = 0;
            dllp_tx_cplh = fc_req_cplh;
            dllp_tx_cpld = fc_req_cpld;
        end
    end

    assign dllp_tx_handshake = dllp_tx_valid && dllp_tx_ready;
    assign rx_is_acknak = (dllp_rx_type == DLLP_ACK) ||
                          (dllp_rx_type == DLLP_NAK);
    // ACK/NAK are accepted outside TL capture and either between link packets
    // or before the first beat of a pending packet. The latter avoids a NAK
    // deadlock when the receiver has stopped accepting that pending packet.
    // A simultaneous new TL packet is backpressured for atomic retry updates.
    assign dllp_rx_ready = rst_n && (!rx_is_acknak ||
                           (!cap_active && (!tx_active || (tx_pos == 0))));

    assign cap_first_crc = lcrc32_next(
        lcrc16_next(32'hffff_ffff, {4'h0, next_tx_seq}), tl_tx_data);
    assign cap_next_crc = lcrc32_next(cap_crc, tl_tx_data);

    assign ack_distance = dllp_rx_seq - acked_seq;
    assign ack_amount = ack_distance[4:0];
    assign acknak_accept = dllp_rx_valid && dllp_rx_ready && link_active &&
                           rx_is_acknak &&
                           (ack_distance <= {7'b0, retry_count}) &&
                           ((dllp_rx_type != DLLP_NAK) ||
                            (retry_count != 0));

    assign tl_tx_ready = rst_n && link_active && !replay_active &&
                         !acknak_accept &&
                         (cap_active ||
                          ((retry_count < DEPTH_COUNT) && tl_tx_sop));
    assign add_packet = tl_tx_valid && tl_tx_ready && tl_tx_eop;

    assign link_tx_valid = rst_n && dl_up && tx_active;
    assign link_tx_sop = (tx_pos == 0);
    assign link_tx_eop = (tx_pos == (tx_len - 1'b1));
    assign link_tx_data = retry_mem[send_ptr][tx_pos];
    assign link_tx_done = link_tx_valid && link_tx_ready && link_tx_eop;

    assign link_rx_ready = rst_n && link_active && (rx_state == R_RX) &&
                           !ack_pending;

    assign tl_rx_valid = rst_n && link_active && (rx_state == R_FWD);
    assign tl_rx_sop = (fwd_dw_index == 0);
    assign tl_rx_eop = (fwd_dw_index == (fwd_dw_len - 1'b1));
    assign tl_rx_data = {rx_mem[(2 * fwd_dw_index) + 1],
                         rx_mem[(2 * fwd_dw_index) + 2]};

    assign rx_seq_distance = rx_mem[0][11:0] - next_rx_seq;
    assign retry_occupancy = retry_count;

    // Flow-control initialization and selected CplH/CplD UpdateFC exchange.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fc_state        <= FC_INIT1;
            fc_timer        <= 0;
            fc_req_pending  <= 1'b1;
            fc_req_type     <= DLLP_INIT1;
            fc_req_cplh     <= INIT_CPLH;
            fc_req_cpld     <= INIT_CPLD;
            fc_update_valid <= 1'b0;
            fc_update_cplh  <= 0;
            fc_update_cpld  <= 0;
        end else if (!dl_up) begin
            fc_state        <= FC_INIT1;
            fc_timer        <= 0;
            fc_req_pending  <= 1'b1;
            fc_req_type     <= DLLP_INIT1;
            fc_req_cplh     <= INIT_CPLH;
            fc_req_cpld     <= INIT_CPLD;
            fc_update_valid <= 1'b0;
            fc_update_cplh  <= 0;
            fc_update_cpld  <= 0;
        end else begin
            fc_update_valid <= 1'b0;

            if (dllp_tx_handshake && !ack_pending)
                fc_req_pending <= 1'b0;

            if ((fc_state == FC_INIT1) || (fc_state == FC_INIT2)) begin
                if (fc_timer == FC_RETRY_COUNT) begin
                    fc_timer       <= 0;
                    fc_req_pending <= 1'b1;
                    fc_req_type    <= (fc_state == FC_INIT1) ?
                                      DLLP_INIT1 : DLLP_INIT2;
                    fc_req_cplh    <= INIT_CPLH;
                    fc_req_cpld    <= INIT_CPLD;
                end else begin
                    fc_timer <= fc_timer + 1'b1;
                end
            end else begin
                fc_timer <= 0;
            end

            if (dllp_rx_valid && dllp_rx_ready) begin
                case (dllp_rx_type)
                    DLLP_INIT1: begin
                        if (fc_state == FC_INIT1) begin
                            fc_state       <= FC_INIT2;
                            fc_timer       <= 0;
                            fc_req_pending <= 1'b1;
                            fc_req_type    <= DLLP_INIT2;
                            fc_req_cplh    <= INIT_CPLH;
                            fc_req_cpld    <= INIT_CPLD;
                        end
                    end
                    DLLP_INIT2: begin
                        if (fc_state != FC_ACTIVE) begin
                            fc_state       <= FC_ACTIVE;
                            fc_timer       <= 0;
                            fc_req_pending <= 1'b0;
                        end
                    end
                    DLLP_UPDATE: begin
                        if (fc_state == FC_ACTIVE) begin
                            fc_update_valid <= 1'b1;
                            fc_update_cplh  <= dllp_rx_cplh;
                            fc_update_cpld  <= dllp_rx_cpld;
                        end
                    end
                    default: begin
                        // ACK/NAK are handled by the retry controller.
                    end
                endcase
            end

            if (local_update_valid && (fc_state == FC_ACTIVE)) begin
                fc_req_pending <= 1'b1;
                fc_req_type    <= DLLP_UPDATE;
                fc_req_cplh    <= local_update_cplh;
                fc_req_cpld    <= local_update_cpld;
            end
        end
    end

    // TL-to-link capture, sequence assignment, LCRC generation and replay.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            alloc_ptr      <= 0;
            send_ptr       <= 0;
            ack_ptr        <= 0;
            retry_count    <= 0;
            send_count     <= 0;
            acked_seq      <= 12'hfff;
            replay_active  <= 1'b0;
            cap_active     <= 1'b0;
            cap_dw_index   <= 0;
            cap_crc        <= 32'hffff_ffff;
            tx_active      <= 1'b0;
            tx_pos         <= 0;
            tx_len         <= 0;
            next_tx_seq    <= 0;
            replay_count   <= 0;
        end else if (!dl_up) begin
            alloc_ptr      <= 0;
            send_ptr       <= 0;
            ack_ptr        <= 0;
            retry_count    <= 0;
            send_count     <= 0;
            acked_seq      <= 12'hfff;
            replay_active  <= 1'b0;
            cap_active     <= 1'b0;
            cap_dw_index   <= 0;
            cap_crc        <= 32'hffff_ffff;
            tx_active      <= 1'b0;
            tx_pos         <= 0;
            tx_len         <= 0;
            next_tx_seq    <= 0;
            replay_count   <= 0;
        end else begin
            if (acknak_accept) begin
                acked_seq   <= dllp_rx_seq;
                ack_ptr     <= ptr_add(ack_ptr, ack_amount);
                retry_count <= retry_count - ack_amount;
                if (dllp_rx_type == DLLP_NAK) begin
                    send_ptr      <= ptr_add(ack_ptr, ack_amount);
                    send_count    <= retry_count - ack_amount;
                    replay_active <= ((retry_count - ack_amount) != 0);
                    // If a pending next packet had not transferred its first
                    // beat, cancel that start; replay reloads the right frame.
                    tx_active     <= 1'b0;
                    tx_pos        <= 0;
                    if ((retry_count - ack_amount) != 0)
                        replay_count <= replay_count + 1'b1;
                end
            end else if (add_packet) begin
                retry_count <= retry_count + 1'b1;
            end

            if (!acknak_accept || (dllp_rx_type != DLLP_NAK)) begin
                case ({add_packet, link_tx_done})
                    2'b10: send_count <= send_count + 1'b1;
                    2'b01: send_count <= send_count - 1'b1;
                    default: send_count <= send_count;
                endcase
                if (link_tx_done)
                    send_ptr <= ptr_inc(send_ptr);
            end

            if (link_tx_done && replay_active && (send_count == 1))
                replay_active <= 1'b0;

            if (add_packet) begin
                alloc_ptr   <= ptr_inc(alloc_ptr);
                next_tx_seq <= next_tx_seq + 1'b1;
            end

            if (tl_tx_valid && tl_tx_ready) begin
                if (!cap_active) begin
                    cap_dw_index <= 1;
                    retry_mem[alloc_ptr][0] <= {4'h0, next_tx_seq};
                    retry_mem[alloc_ptr][1] <= tl_tx_data[31:16];
                    retry_mem[alloc_ptr][2] <= tl_tx_data[15:0];
                    cap_crc <= cap_first_crc;
                    if (tl_tx_eop) begin
                        retry_mem[alloc_ptr][3] <= ~cap_first_crc[31:16];
                        retry_mem[alloc_ptr][4] <= ~cap_first_crc[15:0];
                        retry_len[alloc_ptr] <= FRAME_W'(5);
                        cap_active <= 1'b0;
                    end else begin
                        cap_active <= 1'b1;
                    end
                end else begin
                    retry_mem[alloc_ptr][(2 * cap_dw_index) + 1] <=
                        tl_tx_data[31:16];
                    retry_mem[alloc_ptr][(2 * cap_dw_index) + 2] <=
                        tl_tx_data[15:0];
                    cap_crc <= cap_next_crc;
                    if (tl_tx_eop) begin
                        retry_mem[alloc_ptr][(2 * cap_dw_index) + 3] <=
                            ~cap_next_crc[31:16];
                        retry_mem[alloc_ptr][(2 * cap_dw_index) + 4] <=
                            ~cap_next_crc[15:0];
                        retry_len[alloc_ptr] <=
                            FRAME_W'((2 * cap_dw_index) + 5);
                        cap_active <= 1'b0;
                    end else begin
                        cap_dw_index <= cap_dw_index + 1'b1;
                    end
                end
            end

            if (!tx_active && (send_count != 0) &&
                !(acknak_accept && (dllp_rx_type == DLLP_NAK))) begin
                tx_active <= 1'b1;
                tx_pos    <= 0;
                tx_len    <= retry_len[send_ptr];
            end else if (link_tx_valid && link_tx_ready) begin
                if (link_tx_eop) begin
                    tx_active <= 1'b0;
                    tx_pos    <= 0;
                end else begin
                    tx_pos <= tx_pos + 1'b1;
                end
            end
        end
    end

    // Link-to-TL capture, LCRC/sequence checks and ACK/NAK generation.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_state            <= R_RX;
            rx_count            <= 0;
            rx_crc              <= 32'hffff_ffff;
            rx_crc_delay1       <= 32'hffff_ffff;
            rx_prev_data        <= 0;
            rx_lcrc_ok          <= 1'b0;
            rx_overflow         <= 1'b0;
            fwd_dw_index        <= 0;
            fwd_dw_len          <= 0;
            next_rx_seq         <= 0;
            ack_pending         <= 1'b0;
            ack_is_nak          <= 1'b0;
            ack_seq             <= 0;
            lcrc_error_count    <= 0;
            duplicate_count     <= 0;
            sequence_error_count<= 0;
        end else if (!dl_up) begin
            rx_state            <= R_RX;
            rx_count            <= 0;
            rx_crc              <= 32'hffff_ffff;
            rx_crc_delay1       <= 32'hffff_ffff;
            rx_prev_data        <= 0;
            rx_lcrc_ok          <= 1'b0;
            rx_overflow         <= 1'b0;
            fwd_dw_index        <= 0;
            fwd_dw_len          <= 0;
            next_rx_seq         <= 0;
            ack_pending         <= 1'b0;
            ack_is_nak          <= 1'b0;
            ack_seq             <= 0;
            lcrc_error_count    <= 0;
            duplicate_count     <= 0;
            sequence_error_count<= 0;
        end else begin
            if (dllp_tx_handshake && ack_pending)
                ack_pending <= 1'b0;

            case (rx_state)
                R_RX: begin
                    if (link_rx_valid && link_rx_ready) begin
                        if (link_rx_sop) begin
                            rx_mem[0]   <= link_rx_data;
                            rx_count    <= 1;
                            rx_crc      <= lcrc16_next(32'hffff_ffff,
                                                       link_rx_data);
                            rx_crc_delay1 <= 32'hffff_ffff;
                            rx_prev_data  <= link_rx_data;
                            rx_lcrc_ok    <= 1'b0;
                            rx_overflow   <= 1'b0;
                            if (link_rx_eop)
                                rx_state <= R_CHECK;
                        end else if (rx_count != 0) begin
                            if (!rx_overflow) begin
                                rx_mem[rx_count] <= link_rx_data;
                                rx_crc_delay1    <= rx_crc;
                                rx_crc           <= lcrc16_next(rx_crc,
                                                                link_rx_data);
                                rx_prev_data     <= link_rx_data;
                                if ((rx_count == LAST_RX_INDEX) &&
                                    !link_rx_eop) begin
                                    // The final storage slot is legal only on
                                    // EOP; any continuation makes it oversized.
                                    rx_overflow <= 1'b1;
                                end else begin
                                    // In R_CHECK, rx_count includes the EOP
                                    // halfword and therefore equals frame size.
                                    rx_count <= rx_count + 1'b1;
                                end
                            end
                            if (link_rx_eop) begin
                                rx_lcrc_ok <= !rx_overflow &&
                                    ({rx_prev_data, link_rx_data} ==
                                     ~rx_crc_delay1);
                                rx_state <= R_CHECK;
                            end
                        end
                    end
                end

                R_CHECK: begin
                    ack_pending <= 1'b1;
                    ack_seq     <= next_rx_seq - 1'b1;
                    // rx_count is the total halfword count. A three-DWORD TLP
                    // occupies nine halfwords; every valid frame has odd size.
                    if ((rx_count[FRAME_W-1:2] == 0) || !rx_count[0] ||
                        rx_overflow || !rx_lcrc_ok) begin
                        ack_is_nak       <= 1'b1;
                        lcrc_error_count <= lcrc_error_count + 1'b1;
                        rx_state         <= R_RX;
                        rx_count         <= 0;
                    end else if (rx_mem[0][11:0] == next_rx_seq) begin
                        ack_is_nak   <= 1'b0;
                        ack_seq      <= rx_mem[0][11:0];
                        next_rx_seq  <= next_rx_seq + 1'b1;
                        fwd_dw_index <= 0;
                        fwd_dw_len   <= rx_count[FRAME_W-1:1] - 1'b1;
                        rx_state     <= R_FWD;
                        rx_count     <= 0;
                    end else if (rx_seq_distance >= 12'h800) begin
                        // Behind the expected sequence: a duplicate is ACKed
                        // again but never forwarded a second time.
                        ack_is_nak      <= 1'b0;
                        duplicate_count <= duplicate_count + 1'b1;
                        rx_state        <= R_RX;
                        rx_count        <= 0;
                    end else begin
                        // Ahead of the expected sequence: discard and request
                        // replay from the next missing TLP.
                        ack_is_nak          <= 1'b1;
                        sequence_error_count<= sequence_error_count + 1'b1;
                        rx_state            <= R_RX;
                        rx_count            <= 0;
                    end
                end

                R_FWD: begin
                    if (tl_rx_valid && tl_rx_ready) begin
                        if (tl_rx_eop) begin
                            fwd_dw_index <= 0;
                            rx_state     <= R_RX;
                        end else begin
                            fwd_dw_index <= fwd_dw_index + 1'b1;
                        end
                    end
                end

                default: begin
                    rx_state <= R_RX;
                    rx_count <= 0;
                end
            endcase
        end
    end

endmodule

`timescale 1ns/1ps

module tb_pcie_data_link;
    localparam logic [2:0] DLLP_ACK = 3'd0;
    localparam logic [2:0] DLLP_NAK = 3'd1;

    logic clk = 1'b0;
    logic rst_n;
    logic dl_up;

    logic a_tl_rx_valid, a_tl_rx_sop, a_tl_rx_eop;
    logic [31:0] a_tl_rx_data;
    logic a_tl_tx_valid, a_tl_tx_ready, a_tl_tx_sop, a_tl_tx_eop;
    logic [31:0] a_tl_tx_data;

    logic b_tl_rx_valid, b_tl_rx_ready, b_tl_rx_sop, b_tl_rx_eop;
    logic [31:0] b_tl_rx_data;
    logic b_tl_tx_ready;

    logic a_link_tx_valid, a_link_tx_ready, a_link_tx_sop, a_link_tx_eop;
    logic [15:0] a_link_tx_data;
    logic a_link_rx_ready;
    logic b_link_tx_valid, b_link_tx_sop, b_link_tx_eop;
    logic [15:0] b_link_tx_data;
    logic b_link_rx_valid, b_link_rx_ready, b_link_rx_sop, b_link_rx_eop;
    logic [15:0] b_link_rx_data;

    logic raw_b_enable;
    logic raw_b_valid, raw_b_sop, raw_b_eop;
    logic [15:0] raw_b_data;
    logic drop_a2b;
    logic corrupt_armed;
    logic suppress_acknak;

    logic a_dllp_rx_valid, a_dllp_rx_ready;
    logic [2:0] a_dllp_rx_type;
    logic [11:0] a_dllp_rx_seq;
    logic [7:0] a_dllp_rx_cplh;
    logic [11:0] a_dllp_rx_cpld;
    logic a_dllp_tx_valid, a_dllp_tx_ready;
    logic [2:0] a_dllp_tx_type;
    logic [11:0] a_dllp_tx_seq;
    logic [7:0] a_dllp_tx_cplh;
    logic [11:0] a_dllp_tx_cpld;

    logic b_dllp_rx_valid, b_dllp_rx_ready;
    logic [2:0] b_dllp_rx_type;
    logic [11:0] b_dllp_rx_seq;
    logic [7:0] b_dllp_rx_cplh;
    logic [11:0] b_dllp_rx_cpld;
    logic b_dllp_tx_valid, b_dllp_tx_ready;
    logic [2:0] b_dllp_tx_type;
    logic [11:0] b_dllp_tx_seq;
    logic [7:0] b_dllp_tx_cplh;
    logic [11:0] b_dllp_tx_cpld;

    logic a_local_update_valid;
    logic [7:0] a_local_update_cplh;
    logic [11:0] a_local_update_cpld;
    logic a_fc_update_valid, b_fc_update_valid;
    logic [7:0] a_fc_update_cplh, b_fc_update_cplh;
    logic [11:0] a_fc_update_cpld, b_fc_update_cpld;
    logic a_link_active, b_link_active;

    logic [11:0] a_next_tx_seq, a_next_rx_seq;
    logic [11:0] b_next_tx_seq, b_next_rx_seq;
    logic [4:0] a_retry_occupancy, b_retry_occupancy;
    logic [31:0] a_replay_count, b_replay_count;
    logic [31:0] a_lcrc_error_count, b_lcrc_error_count;
    logic [31:0] a_duplicate_count, b_duplicate_count;
    logic [31:0] a_sequence_error_count, b_sequence_error_count;

    logic [31:0] tl_stimulus [0:31];
    logic [31:0] b_observed [0:255];
    integer b_packet_len [0:31];
    integer b_packet_count;
    integer b_observed_dw_count;
    integer b_current_len;
    integer b_fc_update_count;
    integer a_link_frame_count;
    integer b_ack_count, b_nak_count;
    logic [11:0] b_last_acknak_seq;
    logic [7:0] b_last_fc_cplh;
    logic [11:0] b_last_fc_cpld;

    logic [15:0] raw_frame [0:66];
    integer raw_frame_len;
    integer errors = 0;
    integer i;

    always #5 clk = ~clk;

    function automatic logic [31:0] test_word(
        input integer packet_number,
        input integer dw_index
    );
        begin
            case (dw_index)
                0: test_word = 32'h0100_0000 |
                               ((packet_number & 8'hff) << 16);
                1: test_word = 32'h0200_0000 |
                               ((packet_number & 8'hff) << 8) | 32'hf;
                default: test_word = 32'h0300_0000 |
                                     (packet_number & 16'hffff);
            endcase
        end
    endfunction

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

    // A-to-B TLP stream, with optional raw injection, dropping and LCRC damage.
    assign a_link_tx_ready = raw_b_enable ? 1'b0 :
                             (drop_a2b ? 1'b1 : b_link_rx_ready);
    assign b_link_rx_valid = raw_b_enable ? raw_b_valid :
                             (a_link_tx_valid && !drop_a2b);
    assign b_link_rx_sop = raw_b_enable ? raw_b_sop : a_link_tx_sop;
    assign b_link_rx_eop = raw_b_enable ? raw_b_eop : a_link_tx_eop;
    assign b_link_rx_data = raw_b_enable ? raw_b_data :
        (a_link_tx_data ^
         ((corrupt_armed && a_link_tx_eop) ? 16'h0001 : 16'h0000));

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            corrupt_armed <= 1'b0;
        else if (corrupt_armed && a_link_tx_valid && a_link_tx_ready &&
                 a_link_tx_eop)
            corrupt_armed <= 1'b0;
    end

    // B-to-A DLLPs can be consumed and discarded to model missing ACKs.
    assign a_dllp_rx_valid = b_dllp_tx_valid &&
        !(suppress_acknak &&
          ((b_dllp_tx_type == DLLP_ACK) || (b_dllp_tx_type == DLLP_NAK)));
    assign b_dllp_tx_ready = (suppress_acknak &&
          ((b_dllp_tx_type == DLLP_ACK) || (b_dllp_tx_type == DLLP_NAK))) ?
          1'b1 : a_dllp_rx_ready;
    assign a_dllp_rx_type = b_dllp_tx_type;
    assign a_dllp_rx_seq = b_dllp_tx_seq;
    assign a_dllp_rx_cplh = b_dllp_tx_cplh;
    assign a_dllp_rx_cpld = b_dllp_tx_cpld;

    // A-to-B DLLPs and B-to-A TLPs are directly connected.
    assign b_dllp_rx_valid = a_dllp_tx_valid;
    assign a_dllp_tx_ready = b_dllp_rx_ready;
    assign b_dllp_rx_type = a_dllp_tx_type;
    assign b_dllp_rx_seq = a_dllp_tx_seq;
    assign b_dllp_rx_cplh = a_dllp_tx_cplh;
    assign b_dllp_rx_cpld = a_dllp_tx_cpld;

    pcie_data_link dut_a (
        .clk(clk), .rst_n(rst_n), .dl_up(dl_up),
        .tl_rx_valid(a_tl_rx_valid), .tl_rx_ready(1'b1),
        .tl_rx_sop(a_tl_rx_sop), .tl_rx_eop(a_tl_rx_eop),
        .tl_rx_data(a_tl_rx_data),
        .tl_tx_valid(a_tl_tx_valid), .tl_tx_ready(a_tl_tx_ready),
        .tl_tx_sop(a_tl_tx_sop), .tl_tx_eop(a_tl_tx_eop),
        .tl_tx_data(a_tl_tx_data),
        .link_rx_valid(b_link_tx_valid), .link_rx_ready(a_link_rx_ready),
        .link_rx_sop(b_link_tx_sop), .link_rx_eop(b_link_tx_eop),
        .link_rx_data(b_link_tx_data),
        .link_tx_valid(a_link_tx_valid), .link_tx_ready(a_link_tx_ready),
        .link_tx_sop(a_link_tx_sop), .link_tx_eop(a_link_tx_eop),
        .link_tx_data(a_link_tx_data),
        .dllp_rx_valid(a_dllp_rx_valid), .dllp_rx_ready(a_dllp_rx_ready),
        .dllp_rx_type(a_dllp_rx_type), .dllp_rx_seq(a_dllp_rx_seq),
        .dllp_rx_cplh(a_dllp_rx_cplh), .dllp_rx_cpld(a_dllp_rx_cpld),
        .dllp_tx_valid(a_dllp_tx_valid), .dllp_tx_ready(a_dllp_tx_ready),
        .dllp_tx_type(a_dllp_tx_type), .dllp_tx_seq(a_dllp_tx_seq),
        .dllp_tx_cplh(a_dllp_tx_cplh), .dllp_tx_cpld(a_dllp_tx_cpld),
        .local_update_valid(a_local_update_valid),
        .local_update_cplh(a_local_update_cplh),
        .local_update_cpld(a_local_update_cpld),
        .fc_update_valid(a_fc_update_valid),
        .fc_update_cplh(a_fc_update_cplh), .fc_update_cpld(a_fc_update_cpld),
        .link_active(a_link_active), .next_tx_seq(a_next_tx_seq),
        .next_rx_seq(a_next_rx_seq), .retry_occupancy(a_retry_occupancy),
        .replay_count(a_replay_count), .lcrc_error_count(a_lcrc_error_count),
        .duplicate_count(a_duplicate_count),
        .sequence_error_count(a_sequence_error_count)
    );

    pcie_data_link dut_b (
        .clk(clk), .rst_n(rst_n), .dl_up(dl_up),
        .tl_rx_valid(b_tl_rx_valid), .tl_rx_ready(b_tl_rx_ready),
        .tl_rx_sop(b_tl_rx_sop), .tl_rx_eop(b_tl_rx_eop),
        .tl_rx_data(b_tl_rx_data),
        .tl_tx_valid(1'b0), .tl_tx_ready(b_tl_tx_ready),
        .tl_tx_sop(1'b0), .tl_tx_eop(1'b0), .tl_tx_data(32'b0),
        .link_rx_valid(b_link_rx_valid), .link_rx_ready(b_link_rx_ready),
        .link_rx_sop(b_link_rx_sop), .link_rx_eop(b_link_rx_eop),
        .link_rx_data(b_link_rx_data),
        .link_tx_valid(b_link_tx_valid), .link_tx_ready(a_link_rx_ready),
        .link_tx_sop(b_link_tx_sop), .link_tx_eop(b_link_tx_eop),
        .link_tx_data(b_link_tx_data),
        .dllp_rx_valid(b_dllp_rx_valid), .dllp_rx_ready(b_dllp_rx_ready),
        .dllp_rx_type(b_dllp_rx_type), .dllp_rx_seq(b_dllp_rx_seq),
        .dllp_rx_cplh(b_dllp_rx_cplh), .dllp_rx_cpld(b_dllp_rx_cpld),
        .dllp_tx_valid(b_dllp_tx_valid), .dllp_tx_ready(b_dllp_tx_ready),
        .dllp_tx_type(b_dllp_tx_type), .dllp_tx_seq(b_dllp_tx_seq),
        .dllp_tx_cplh(b_dllp_tx_cplh), .dllp_tx_cpld(b_dllp_tx_cpld),
        .local_update_valid(1'b0), .local_update_cplh(8'b0),
        .local_update_cpld(12'b0),
        .fc_update_valid(b_fc_update_valid),
        .fc_update_cplh(b_fc_update_cplh), .fc_update_cpld(b_fc_update_cpld),
        .link_active(b_link_active), .next_tx_seq(b_next_tx_seq),
        .next_rx_seq(b_next_rx_seq), .retry_occupancy(b_retry_occupancy),
        .replay_count(b_replay_count), .lcrc_error_count(b_lcrc_error_count),
        .duplicate_count(b_duplicate_count),
        .sequence_error_count(b_sequence_error_count)
    );

    always @(posedge clk) begin
        if (!rst_n) begin
            b_packet_count = 0;
            b_observed_dw_count = 0;
            b_current_len = 0;
            b_fc_update_count = 0;
            a_link_frame_count = 0;
            b_ack_count = 0;
            b_nak_count = 0;
            b_last_acknak_seq = 0;
            b_last_fc_cplh = 0;
            b_last_fc_cpld = 0;
        end else begin
            if (a_link_tx_valid && a_link_tx_ready && a_link_tx_eop)
                a_link_frame_count = a_link_frame_count + 1;
            if (b_dllp_tx_valid && b_dllp_tx_ready) begin
                if (b_dllp_tx_type == DLLP_ACK)
                    b_ack_count = b_ack_count + 1;
                else if (b_dllp_tx_type == DLLP_NAK)
                    b_nak_count = b_nak_count + 1;
                if ((b_dllp_tx_type == DLLP_ACK) ||
                    (b_dllp_tx_type == DLLP_NAK))
                    b_last_acknak_seq = b_dllp_tx_seq;
            end
            if (b_tl_rx_valid && b_tl_rx_ready) begin
                if (b_tl_rx_sop)
                    b_current_len = 0;
                b_observed[b_observed_dw_count] = b_tl_rx_data;
                b_observed_dw_count = b_observed_dw_count + 1;
                b_current_len = b_current_len + 1;
                if (b_tl_rx_eop) begin
                    b_packet_len[b_packet_count] = b_current_len;
                    b_packet_count = b_packet_count + 1;
                end
            end
            if (b_fc_update_valid) begin
                b_fc_update_count = b_fc_update_count + 1;
                b_last_fc_cplh = b_fc_update_cplh;
                b_last_fc_cpld = b_fc_update_cpld;
            end
        end
    end

    task automatic check_value(
        input logic [31:0] actual,
        input logic [31:0] expected,
        input string label
    );
        begin
            if (actual !== expected) begin
                $error("%s: actual=%0d/0x%08x expected=%0d/0x%08x",
                       label, actual, actual, expected, expected);
                errors = errors + 1;
            end
        end
    endtask

    task automatic make_test_tlp(input integer packet_number);
        integer n;
        begin
            for (n = 0; n < 3; n = n + 1)
                tl_stimulus[n] = test_word(packet_number, n);
        end
    endtask

    task automatic send_a_tlp(input integer packet_number);
        integer n;
        begin
            make_test_tlp(packet_number);
            for (n = 0; n < 3; n = n + 1) begin
                @(negedge clk);
                a_tl_tx_valid = 1'b1;
                a_tl_tx_sop = (n == 0);
                a_tl_tx_eop = (n == 2);
                a_tl_tx_data = tl_stimulus[n];
                @(posedge clk);
                while (!a_tl_tx_ready)
                    @(posedge clk);
            end
            @(negedge clk);
            a_tl_tx_valid = 1'b0;
            a_tl_tx_sop = 1'b0;
            a_tl_tx_eop = 1'b0;
            a_tl_tx_data = 0;
        end
    endtask

    task automatic make_raw_frame(
        input logic [11:0] seq_num,
        input integer packet_number
    );
        logic [31:0] crc;
        logic [31:0] word;
        integer n;
        begin
            raw_frame[0] = {4'h0, seq_num};
            crc = lcrc16_next(32'hffff_ffff, raw_frame[0]);
            for (n = 0; n < 3; n = n + 1) begin
                word = test_word(packet_number, n);
                raw_frame[(2*n)+1] = word[31:16];
                raw_frame[(2*n)+2] = word[15:0];
                crc = lcrc16_next(crc, raw_frame[(2*n)+1]);
                crc = lcrc16_next(crc, raw_frame[(2*n)+2]);
            end
            raw_frame[7] = ~crc[31:16];
            raw_frame[8] = ~crc[15:0];
            raw_frame_len = 9;
        end
    endtask

    task automatic send_raw_frame;
        integer n;
        begin
            for (n = 0; n < raw_frame_len; n = n + 1) begin
                @(negedge clk);
                raw_b_valid = 1'b1;
                raw_b_sop = (n == 0);
                raw_b_eop = (n == raw_frame_len-1);
                raw_b_data = raw_frame[n];
                @(posedge clk);
                while (!b_link_rx_ready)
                    @(posedge clk);
            end
            @(negedge clk);
            raw_b_valid = 1'b0;
            raw_b_sop = 1'b0;
            raw_b_eop = 1'b0;
            raw_b_data = 0;
        end
    endtask

    task automatic wait_b_packets(input integer expected);
        integer timeout;
        begin
            timeout = 0;
            while ((b_packet_count < expected) && (timeout < 500)) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            check_value(b_packet_count, expected, "B received packet count");
        end
    endtask

    task automatic wait_a_retry(input integer expected);
        integer timeout;
        begin
            timeout = 0;
            while ((a_retry_occupancy != expected) && (timeout < 500)) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            check_value(a_retry_occupancy, expected, "A retry occupancy");
        end
    endtask

    task automatic wait_a_frames(input integer expected);
        integer timeout;
        begin
            timeout = 0;
            while ((a_link_frame_count < expected) && (timeout < 500)) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            check_value(a_link_frame_count, expected,
                        "A completed link frame count");
        end
    endtask

    function automatic logic [31:0] selected_b_counter(input integer selector);
        begin
            case (selector)
                0: selected_b_counter = b_fc_update_count;
                1: selected_b_counter = b_lcrc_error_count;
                2: selected_b_counter = b_duplicate_count;
                3: selected_b_counter = b_sequence_error_count;
                4: selected_b_counter = b_ack_count;
                5: selected_b_counter = b_nak_count;
                default: selected_b_counter = 32'hffff_ffff;
            endcase
        end
    endfunction

    task automatic wait_counter(
        input integer selector,
        input integer expected,
        input string label
    );
        integer timeout;
        begin
            timeout = 0;
            while ((selected_b_counter(selector) != expected) &&
                   (timeout < 500)) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            check_value(selected_b_counter(selector), expected, label);
        end
    endtask

    task automatic check_b_packet(
        input integer packet_index,
        input integer packet_tag
    );
        integer n;
        begin
            check_value(b_packet_len[packet_index], 3, "Forwarded TLP length");
            for (n = 0; n < 3; n = n + 1)
                check_value(b_observed[(3*packet_index)+n],
                            test_word(packet_tag, n), "Forwarded TLP data");
        end
    endtask

    task automatic reset_and_initialize;
        integer timeout;
        begin
            rst_n = 1'b0;
            dl_up = 1'b0;
            a_tl_tx_valid = 0;
            a_tl_tx_sop = 0;
            a_tl_tx_eop = 0;
            a_tl_tx_data = 0;
            b_tl_rx_ready = 1'b1;
            raw_b_enable = 0;
            raw_b_valid = 0;
            raw_b_sop = 0;
            raw_b_eop = 0;
            raw_b_data = 0;
            drop_a2b = 0;
            suppress_acknak = 0;
            a_local_update_valid = 0;
            a_local_update_cplh = 0;
            a_local_update_cpld = 0;
            repeat (4) @(posedge clk);
            @(negedge clk);
            rst_n = 1'b1;
            dl_up = 1'b1;
            timeout = 0;
            while ((!a_link_active || !b_link_active) && (timeout < 100)) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            check_value(a_link_active, 1, "A link active after InitFC");
            check_value(b_link_active, 1, "B link active after InitFC");
        end
    endtask

`ifdef DEBUG_DLL
    always @(posedge clk) begin
        if (a_link_tx_valid && a_link_tx_ready)
            $display("DBG A2B pos=%0d data=%04x sop=%0b eop=%0b time=%0t",
                     dut_a.tx_pos, a_link_tx_data, a_link_tx_sop,
                     a_link_tx_eop, $time);
        if (dut_b.rx_state == 1)
            $display("DBG CHECK count=%0d ok=%0b crc=%08x delay=%08x prev=%04x seq=%03x expected=%03x time=%0t",
                     dut_b.rx_count, dut_b.rx_lcrc_ok, dut_b.rx_crc,
                     dut_b.rx_crc_delay1, dut_b.rx_prev_data,
                     dut_b.rx_mem[0][11:0], dut_b.next_rx_seq, $time);
        if (b_dllp_tx_valid && (b_dllp_tx_type == DLLP_NAK))
            $display("DBG NAK seq=%03x ready=%0b A_accept=%0b distance=%03x retry=%0d tx=%0b cap=%0b time=%0t",
                     b_dllp_tx_seq, b_dllp_tx_ready, dut_a.acknak_accept,
                     dut_a.ack_distance, dut_a.retry_count, dut_a.tx_active,
                     dut_a.cap_active, $time);
    end
`endif

    initial begin
        // Test 1: InitFC1/InitFC2 and selected UpdateFC propagation.
        $display("TEST 1: InitFC and UpdateFC propagation");
        reset_and_initialize();
        check_value(a_next_tx_seq, 0, "Initial A TX sequence");
        check_value(b_next_rx_seq, 0, "Initial B RX sequence");
        @(negedge clk);
        a_local_update_valid = 1'b1;
        a_local_update_cplh = 8'h12;
        a_local_update_cpld = 12'h123;
        @(negedge clk);
        a_local_update_valid = 1'b0;
        wait_counter(0, 1, "B UpdateFC pulse count");
        check_value(b_last_fc_cplh, 8'h12, "UpdateFC CplH value");
        check_value(b_last_fc_cpld, 12'h123, "UpdateFC CplD value");

        // Test 2: Normal sequence assignment, LCRC checking and ACK purge.
        $display("TEST 2: normal TLP transfer and ACK");
        reset_and_initialize();
        send_a_tlp(0);
        wait_b_packets(1);
        wait_a_retry(0);
        check_b_packet(0, 0);
        check_value(a_next_tx_seq, 1, "A next TX sequence after one TLP");
        check_value(b_next_rx_seq, 1, "B next RX sequence after one TLP");
        check_value(b_lcrc_error_count, 0, "Unexpected LCRC error");

        // Test 3: The complete TLP remains stable while the receiver stalls.
        $display("TEST 3: receive backpressure stability");
        reset_and_initialize();
        b_tl_rx_ready = 1'b0;
        send_a_tlp(1);
        while (!b_tl_rx_valid)
            @(posedge clk);
        check_value(b_tl_rx_data, test_word(1, 0), "Initial stalled DWORD");
        repeat (4) begin
            @(posedge clk);
            check_value(b_tl_rx_valid, 1, "TL valid held under backpressure");
            check_value(b_tl_rx_data, test_word(1, 0), "Stable stalled DWORD");
            check_value(b_tl_rx_sop, 1, "SOP held under backpressure");
        end
        @(negedge clk);
        b_tl_rx_ready = 1'b1;
        wait_b_packets(1);
        check_b_packet(0, 1);

        // Test 4: The ACK for packet 2 cumulatively acknowledges packets 0/1.
        $display("TEST 4: cumulative ACK across three packets");
        reset_and_initialize();
        suppress_acknak = 1'b1;
        send_a_tlp(0);
        send_a_tlp(1);
        wait_b_packets(2);
        wait_a_retry(2);
        suppress_acknak = 1'b0;
        send_a_tlp(2);
        wait_b_packets(3);
        wait_a_retry(0);
        check_value(a_next_tx_seq, 3, "Three transmitted sequence numbers");
        for (i = 0; i < 3; i = i + 1)
            check_b_packet(i, i);

        // Test 5: An LCRC error causes NAK and a successful exact-once replay.
        $display("TEST 5: LCRC corruption, NAK and replay");
        reset_and_initialize();
        corrupt_armed = 1'b1;
        send_a_tlp(0);
        wait_b_packets(1);
        wait_a_retry(0);
        wait_counter(1, 1, "LCRC error count");
        check_value(a_replay_count, 1, "Replay sequence count");
        check_b_packet(0, 0);
        check_value(b_next_rx_seq, 1, "RX sequence advances only once");

        // Test 6: Lose two TLPs, reject a future TLP, then replay all three.
        $display("TEST 6: multi-packet replay and future-sequence rejection");
        reset_and_initialize();
        drop_a2b = 1'b1;
        suppress_acknak = 1'b1;
        send_a_tlp(0);
        send_a_tlp(1);
        wait_a_retry(2);
        wait_a_frames(2);
        check_value(b_packet_count, 0, "Dropped TLPs are not delivered");
        drop_a2b = 1'b0;
        suppress_acknak = 1'b0;
        send_a_tlp(2);
        wait_b_packets(3);
        wait_a_retry(0);
        check_value(a_replay_count, 1, "Three-TLP replay sequence count");
        check_value(b_sequence_error_count, 1, "Future sequence error count");
        check_value(b_next_rx_seq, 3, "RX sequence after three replays");
        for (i = 0; i < 3; i = i + 1)
            check_b_packet(i, i);

        // Test 7: Four unacknowledged TLPs fill the bounded retry buffer.
        $display("TEST 7: retry-buffer full backpressure");
        reset_and_initialize();
        suppress_acknak = 1'b1;
        for (i = 0; i < 4; i = i + 1)
            send_a_tlp(i);
        wait_b_packets(4);
        wait_a_retry(4);
        @(negedge clk);
        a_tl_tx_valid = 1'b1;
        a_tl_tx_sop = 1'b1;
        a_tl_tx_eop = 1'b0;
        a_tl_tx_data = test_word(4, 0);
        repeat (4) begin
            @(posedge clk);
            check_value(a_tl_tx_ready, 0, "Full retry buffer backpressure");
            check_value(a_next_tx_seq, 4, "No sequence allocated while full");
            check_value(a_retry_occupancy, 4, "Retry occupancy remains bounded");
        end
        @(negedge clk);
        a_tl_tx_valid = 1'b0;
        a_tl_tx_sop = 1'b0;

        // Test 8: A duplicate is ACKed again but is never forwarded twice.
        $display("TEST 8: duplicate suppression and repeated ACK");
        reset_and_initialize();
        raw_b_enable = 1'b1;
        make_raw_frame(12'd0, 8);
        send_raw_frame();
        wait_b_packets(1);
        wait_counter(4, 1, "ACK for original raw TLP");
        send_raw_frame();
        wait_counter(2, 1, "Duplicate packet count");
        wait_counter(4, 2, "Repeated ACK for duplicate TLP");
        check_value(b_last_acknak_seq, 0, "Duplicate ACK sequence");
        check_value(b_packet_count, 1, "Duplicate is not forwarded twice");
        check_value(b_next_rx_seq, 1, "Duplicate does not advance RX sequence");
        check_b_packet(0, 8);

        // Test 9: A future raw frame is NAKed/discarded; the missing frame works.
        $display("TEST 9: raw future-sequence discard and recovery");
        reset_and_initialize();
        raw_b_enable = 1'b1;
        make_raw_frame(12'd1, 9);
        send_raw_frame();
        wait_counter(3, 1, "Raw future sequence error");
        wait_counter(5, 1, "NAK for raw future TLP");
        check_value(b_last_acknak_seq, 12'hfff, "Future NAK sequence");
        repeat (5) @(posedge clk);
        check_value(b_packet_count, 0, "Future TLP is not forwarded");
        check_value(b_next_rx_seq, 0, "Future TLP does not advance RX sequence");
        make_raw_frame(12'd0, 10);
        send_raw_frame();
        wait_b_packets(1);
        check_b_packet(0, 10);

        if (errors == 0) begin
            $display("PASS: all Data Link directed tests passed");
            $finish;
        end else begin
            $fatal(1, "FAIL: %0d Data Link test errors", errors);
        end
    end

    initial begin
        #2000000;
        $fatal(1, "FAIL: global Data Link test timeout");
    end

endmodule

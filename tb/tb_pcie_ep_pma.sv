`timescale 1ns/1ps

module tb_pcie_ep_pma;
    localparam logic [31:0] BAR_BASE = 32'h1000_0000;
    localparam logic [2:0] DLLP_ACK = 3'd0;
    localparam logic [2:0] DLLP_NAK = 3'd1;
    localparam logic [2:0] DLLP_INIT1 = 3'd2;
    localparam logic [2:0] DLLP_INIT2 = 3'd3;
    localparam logic [2:0] DLLP_UPDATE = 3'd4;

    logic clk = 1'b0;
    logic bit_clk = 1'b0;
    logic rst_n;
    logic pcs_enable;
    logic dut_retrain, dut_realign;
    logic host_phy_tx_valid;
    logic [9:0] host_phy_tx_code;
    logic host_pma_rx_valid, host_pma_locked;
    logic [9:0] host_pma_rx_code;
    logic [3:0] host_pma_bit_offset;
    logic [31:0] host_pma_lock_count;
    logic dut_serial_tx, host_serial_tx, dut_serial_rx, host_serial_rx;
    logic host_to_dut_error, host_to_dut_slip;
    logic [31:0] serial_error_injections, serial_slip_injections;
    logic dut_pma_locked;
    logic [3:0] dut_pma_bit_offset;
    logic [31:0] dut_pma_lock_count;
    logic [31:0] host_code_errors, host_disp_errors;
    logic [31:0] host_previous_code_errors, host_previous_disp_errors;
    logic host_error_realign;
    logic dut_link_up, host_link_up, dut_aligned, host_aligned;
    logic [2:0] dut_ltssm_state, host_ltssm_state;
    logic [31:0] dut_code_errors, dut_disp_errors, dut_frame_errors;
    logic [31:0] dut_overflows, dut_underflows;

    logic link_rx_valid, link_rx_ready, link_rx_sop, link_rx_eop;
    logic [15:0] link_rx_data;
    logic link_tx_valid, link_tx_ready, link_tx_sop, link_tx_eop;
    logic [15:0] link_tx_data;

    logic dllp_rx_valid, dllp_rx_ready;
    logic [2:0] dllp_rx_type;
    logic [11:0] dllp_rx_seq;
    logic [7:0] dllp_rx_cplh;
    logic [11:0] dllp_rx_cpld;
    logic dllp_tx_valid, dllp_tx_ready;
    logic [2:0] dllp_tx_type;
    logic [11:0] dllp_tx_seq;
    logic [7:0] dllp_tx_cplh;
    logic [11:0] dllp_tx_cpld;

    logic link_active;
    logic cfg_memory_enable;
    logic [31:0] cfg_bar0_base, cfg_bar0_mask;
    logic [15:0] cfg_completer_id;
    logic error_valid;
    logic [3:0] error_code;
    logic [7:0] credit_cplh;
    logic [11:0] credit_cpld;
    logic [11:0] next_tx_seq, next_rx_seq;
    logic [4:0] retry_occupancy;
    logic [31:0] replay_count, lcrc_error_count;
    logic [31:0] duplicate_count, sequence_error_count;

    logic [31:0] in_tlp [0:35];
    logic [15:0] in_frame [0:74];
    integer in_frame_len;

    logic [15:0] out_frame [0:66];
    logic [31:0] out_tlp [0:31];
    integer out_count;
    integer out_tlp_len;
    integer completion_count;
    logic [11:0] last_out_seq;
    logic [11:0] expected_out_seq;
    integer dllp_ack_count, dllp_nak_count;
    logic [11:0] last_rx_acknak_seq;

    integer errors = 0;
    integer i;

    pcie_ep_pma_top #(
        .CPLH_INIT(2), .CPLD_INIT(2), .RETRY_DEPTH(4)
    ) dut (
        .clk(clk), .bit_clk(bit_clk), .rst_n(rst_n),
        .pcs_enable(pcs_enable), .pcs_retrain(dut_retrain),
        .pma_realign(dut_realign),
        .rx_serial(dut_serial_rx), .tx_serial(dut_serial_tx),
        .dllp_rx_valid(dllp_rx_valid), .dllp_rx_ready(dllp_rx_ready),
        .dllp_rx_type(dllp_rx_type), .dllp_rx_seq(dllp_rx_seq),
        .dllp_rx_cplh(dllp_rx_cplh), .dllp_rx_cpld(dllp_rx_cpld),
        .dllp_tx_valid(dllp_tx_valid), .dllp_tx_ready(dllp_tx_ready),
        .dllp_tx_type(dllp_tx_type), .dllp_tx_seq(dllp_tx_seq),
        .dllp_tx_cplh(dllp_tx_cplh), .dllp_tx_cpld(dllp_tx_cpld),
        .local_update_valid(1'b0), .local_update_cplh(8'b0),
        .local_update_cpld(12'b0), .link_up(dut_link_up),
        .ltssm_state(dut_ltssm_state), .rx_aligned(dut_aligned),
        .pma_rx_locked(dut_pma_locked),
        .pma_rx_bit_offset(dut_pma_bit_offset),
        .pma_rx_lock_count(dut_pma_lock_count), .link_active(link_active),
        .cfg_memory_enable(cfg_memory_enable), .cfg_bar0_base(cfg_bar0_base),
        .cfg_bar0_mask(cfg_bar0_mask), .cfg_completer_id(cfg_completer_id),
        .error_valid(error_valid), .error_code(error_code),
        .credit_cplh(credit_cplh), .credit_cpld(credit_cpld),
        .next_tx_seq(next_tx_seq), .next_rx_seq(next_rx_seq),
        .retry_occupancy(retry_occupancy), .replay_count(replay_count),
        .lcrc_error_count(lcrc_error_count),
        .duplicate_count(duplicate_count),
        .sequence_error_count(sequence_error_count),
        .ts1_sent_count(), .ts2_sent_count(),
        .code_error_count(dut_code_errors),
        .disparity_error_count(dut_disp_errors),
        .framing_error_count(dut_frame_errors),
        .rx_overflow_count(dut_overflows),
        .tx_underflow_count(dut_underflows)
    );

    pcie_pcs host_pcs (
        .clk(clk), .rst_n(rst_n), .enable(pcs_enable), .retrain(1'b0),
        .rx_code_valid(host_pma_rx_valid), .rx_code(host_pma_rx_code),
        .tx_code_valid(host_phy_tx_valid), .tx_code(host_phy_tx_code),
        .dl_tx_valid(link_rx_valid), .dl_tx_ready(link_rx_ready),
        .dl_tx_eop(link_rx_eop), .dl_tx_data(link_rx_data),
        .dl_rx_valid(link_tx_valid), .dl_rx_ready(link_tx_ready),
        .dl_rx_sop(link_tx_sop), .dl_rx_eop(link_tx_eop),
        .dl_rx_data(link_tx_data),
        .link_up(host_link_up), .ltssm_state(host_ltssm_state),
        .rx_aligned(host_aligned), .rx_link_number(), .rx_lane_number(),
        .ts1_sent_count(), .ts2_sent_count(),
        .code_error_count(host_code_errors),
        .disparity_error_count(host_disp_errors), .framing_error_count(),
        .rx_overflow_count(), .tx_underflow_count()
    );

    assign host_error_realign =
        (host_code_errors != host_previous_code_errors) ||
        (host_disp_errors != host_previous_disp_errors);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            host_previous_code_errors <= 0;
            host_previous_disp_errors <= 0;
        end else begin
            host_previous_code_errors <= host_code_errors;
            host_previous_disp_errors <= host_disp_errors;
        end
    end

    pcie_pma_behavioral host_pma (
        .tx_clk(clk), .bit_clk(bit_clk), .rst_n(rst_n),
        .tx_code_valid(host_phy_tx_valid), .tx_code(host_phy_tx_code),
        .tx_serial(host_serial_tx), .rx_serial(host_serial_rx),
        .realign(host_error_realign), .rx_code_valid(host_pma_rx_valid),
        .rx_code(host_pma_rx_code), .rx_locked(host_pma_locked),
        .rx_bit_offset(host_pma_bit_offset), .rx_lock_count(host_pma_lock_count)
    );

    pcie_serial_channel_behavioral dut_to_host_channel (
        .bit_clk(bit_clk), .rst_n(rst_n), .tx_bit(dut_serial_tx),
        .rx_bit(host_serial_rx), .inject_bit_error(1'b0),
        .inject_bit_slip(1'b0), .bit_error_injection_count(),
        .bit_slip_injection_count()
    );

    pcie_serial_channel_behavioral host_to_dut_channel (
        .bit_clk(bit_clk), .rst_n(rst_n), .tx_bit(host_serial_tx),
        .rx_bit(dut_serial_rx), .inject_bit_error(host_to_dut_error),
        .inject_bit_slip(host_to_dut_slip),
        .bit_error_injection_count(serial_error_injections),
        .bit_slip_injection_count(serial_slip_injections)
    );

    always #50 clk = ~clk;
    always #5 bit_clk = ~bit_clk;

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

    task automatic check_value(
        input logic [31:0] actual,
        input logic [31:0] expected,
        input string label
    );
        begin
            if (actual !== expected) begin
                $error("%s: actual=0x%08x expected=0x%08x",
                       label, actual, expected);
                errors = errors + 1;
            end
        end
    endtask

    // Capture and independently validate every outbound sequence/LCRC frame.
    always @(posedge clk) begin : capture_outbound
        logic [31:0] crc;
        integer n;
        if (!rst_n) begin
            out_count = 0;
            out_tlp_len = 0;
            completion_count = 0;
            last_out_seq = 0;
            expected_out_seq = 0;
            dllp_ack_count = 0;
            dllp_nak_count = 0;
            last_rx_acknak_seq = 0;
        end else begin
            if (!link_active)
                expected_out_seq = 0;
            if (link_tx_valid && link_tx_ready) begin
                if (link_tx_sop)
                    out_count = 0;
                out_frame[out_count] = link_tx_data;
                out_count = out_count + 1;
                if (link_tx_eop) begin
                    crc = 32'hffff_ffff;
                    for (n = 0; n < out_count-2; n = n + 1)
                        crc = lcrc16_next(crc, out_frame[n]);
                    if ({out_frame[out_count-2], out_frame[out_count-1]} !==
                        ~crc) begin
                        $error("Outbound LCRC mismatch");
                        errors = errors + 1;
                    end
                    last_out_seq = out_frame[0][11:0];
                    if (last_out_seq !== expected_out_seq) begin
                        $error("Outbound sequence=%03x expected=%03x",
                               last_out_seq, expected_out_seq);
                        errors = errors + 1;
                    end
                    expected_out_seq = expected_out_seq + 1'b1;
                    out_tlp_len = (out_count - 3) >> 1;
                    for (n = 0; n < out_tlp_len; n = n + 1)
                        out_tlp[n] = {out_frame[(2*n)+1],
                                      out_frame[(2*n)+2]};
                    completion_count = completion_count + 1;
                        end
            end
            if (dllp_tx_valid && dllp_tx_ready) begin
                if (dllp_tx_type == DLLP_ACK) begin
                    dllp_ack_count = dllp_ack_count + 1;
                    last_rx_acknak_seq = dllp_tx_seq;
                end else if (dllp_tx_type == DLLP_NAK) begin
                    dllp_nak_count = dllp_nak_count + 1;
                    last_rx_acknak_seq = dllp_tx_seq;
                end
            end
        end
    end

    task automatic send_dllp(
        input logic [2:0] dllp_type,
        input logic [11:0] sequence_number,
        input logic [7:0] cplh,
        input logic [11:0] cpld
    );
        begin
            @(negedge clk);
            dllp_rx_valid = 1'b1;
            dllp_rx_type = dllp_type;
            dllp_rx_seq = sequence_number;
            dllp_rx_cplh = cplh;
            dllp_rx_cpld = cpld;
            @(posedge clk);
            while (!dllp_rx_ready)
                @(posedge clk);
            @(negedge clk);
            dllp_rx_valid = 1'b0;
            dllp_rx_type = 0;
            dllp_rx_seq = 0;
            dllp_rx_cplh = 0;
            dllp_rx_cpld = 0;
        end
    endtask

    task automatic make_cfg_tlp(
        input logic is_write,
        input logic [7:0] tag,
        input logic [5:0] register_number,
        input logic [3:0] first_be,
        input logic [31:0] write_data
    );
        begin
            in_tlp[0] = 0;
            in_tlp[0][31:29] = is_write ? 3'b010 : 3'b000;
            in_tlp[0][28:24] = 5'b00100;
            in_tlp[0][9:0] = 10'd1;
            in_tlp[1] = {16'hf000, tag, 4'h0, first_be};
            in_tlp[2] = {8'h00, 5'h00, 3'h0, 8'h00,
                         register_number, 2'b00};
            in_tlp[3] = write_data;
        end
    endtask

    task automatic make_mem_tlp(
        input logic is_write,
        input logic [9:0] length,
        input logic [7:0] tag,
        input logic [31:0] address
    );
        integer n;
        begin
            in_tlp[0] = 0;
            in_tlp[0][31:29] = is_write ? 3'b010 : 3'b000;
            in_tlp[0][28:24] = 5'b00000;
            in_tlp[0][9:0] = length;
            in_tlp[1] = {16'hf000, tag,
                         (length == 1) ? 4'h0 : 4'hf, 4'hf};
            in_tlp[2] = address;
            for (n = 0; n < length; n = n + 1)
                in_tlp[n+3] = 32'hc500_0000 | (n & 16'hffff);
        end
    endtask

    task automatic send_link_tlp(
        input logic [11:0] sequence_number,
        input integer dw_count,
        input logic corrupt_lcrc
    );
        logic [31:0] crc;
        integer n;
        begin
            in_frame[0] = {4'h0, sequence_number};
            crc = lcrc16_next(32'hffff_ffff, in_frame[0]);
            for (n = 0; n < dw_count; n = n + 1) begin
                in_frame[(2*n)+1] = in_tlp[n][31:16];
                in_frame[(2*n)+2] = in_tlp[n][15:0];
                crc = lcrc16_next(crc, in_frame[(2*n)+1]);
                crc = lcrc16_next(crc, in_frame[(2*n)+2]);
            end
            in_frame[(2*dw_count)+1] = ~crc[31:16];
            in_frame[(2*dw_count)+2] = ~crc[15:0];
            in_frame_len = (2*dw_count) + 3;
            for (n = 0; n < in_frame_len; n = n + 1) begin
                @(negedge clk);
                link_rx_valid = 1'b1;
                link_rx_sop = (n == 0);
                link_rx_eop = (n == in_frame_len-1);
                link_rx_data = in_frame[n];
                if (corrupt_lcrc && (n == in_frame_len-1))
                    link_rx_data = in_frame[n] ^ 16'h0001;
                @(posedge clk);
                while (!link_rx_ready)
                    @(posedge clk);
            end
            @(negedge clk);
            link_rx_valid = 1'b0;
            link_rx_sop = 1'b0;
            link_rx_eop = 1'b0;
            link_rx_data = 0;
        end
    endtask

    task automatic wait_completions(input integer expected);
        integer timeout;
        begin
            timeout = 0;
            while ((completion_count < expected) && (timeout < 500)) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            check_value(completion_count, expected, "Integrated CplD count");
        end
    endtask

    task automatic wait_naks(input integer expected);
        integer timeout;
        begin
            timeout = 0;
            while ((dllp_nak_count < expected) && (timeout < 100)) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            check_value(dllp_nak_count, expected, "Integrated NAK count");
        end
    endtask

    task automatic acknowledge_completion;
        begin
            send_dllp(DLLP_ACK, last_out_seq, 0, 0);
            while (retry_occupancy != 0)
                @(posedge clk);
        end
    endtask

    integer saved_code_errors, saved_disp_errors;
    logic [31:0] saved_lock_count;

    task automatic wait_serial_links_down;
        integer timeout;
        begin
            timeout = 0;
            while ((dut_link_up || host_link_up) && (timeout < 500)) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            if (dut_link_up || host_link_up) begin
                $error("Serial link did not enter recovery");
                errors = errors + 1;
            end
        end
    endtask

    task automatic wait_serial_links_up;
        integer timeout;
        begin
            timeout = 0;
            while (!(dut_link_up && host_link_up && dut_aligned &&
                     host_aligned && dut_pma_locked && host_pma_locked) &&
                   (timeout < 1000)) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            if (!(dut_link_up && host_link_up && dut_aligned &&
                  host_aligned && dut_pma_locked && host_pma_locked)) begin
                $error("Serial link did not recover DUT=%0d host=%0d lock=%0b/%0b",
                       dut_ltssm_state, host_ltssm_state,
                       dut_pma_locked, host_pma_locked);
                errors = errors + 1;
            end
        end
    endtask

    task automatic recover_data_link_after_retrain(input logic update_credits);
        begin
            send_dllp(DLLP_INIT1, 0, 8'd16, 12'd64);
            send_dllp(DLLP_INIT2, 0, 8'd16, 12'd64);
            while (!link_active)
                @(posedge clk);
            if (update_credits)
                send_dllp(DLLP_UPDATE, 0, 8'd18, 12'd68);
        end
    endtask

    initial begin
        rst_n = 1'b0;
        pcs_enable = 1'b0;
        dut_retrain = 1'b0;
        dut_realign = 1'b0;
        link_rx_valid = 0;
        link_rx_sop = 0;
        link_rx_eop = 0;
        link_rx_data = 0;
        link_tx_ready = 1'b1;
        dllp_rx_valid = 0;
        dllp_rx_type = 0;
        dllp_rx_seq = 0;
        dllp_rx_cplh = 0;
        dllp_rx_cpld = 0;
        dllp_tx_ready = 1'b1;
        host_to_dut_error = 1'b0;
        host_to_dut_slip = 1'b0;

        repeat (4) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        pcs_enable = 1'b1;
        while (!(dut_link_up && host_link_up && dut_aligned && host_aligned &&
                     dut_pma_locked && host_pma_locked))
            @(posedge clk);
        $display("PASS: endpoint and host serial PMA/PCS training");

        $display("TEST 1: serial-integrated InitFC and configuration enumeration");
        send_dllp(DLLP_INIT1, 0, 8'd16, 12'd64);
        send_dllp(DLLP_INIT2, 0, 8'd16, 12'd64);
        while (!link_active)
            @(posedge clk);

        make_cfg_tlp(1'b1, 8'h10, 6'h04, 4'hf, BAR_BASE);
        send_link_tlp(12'd0, 4, 1'b0);
        while (cfg_bar0_base != BAR_BASE)
            @(posedge clk);
        make_cfg_tlp(1'b1, 8'h11, 6'h01, 4'h1, 32'h0000_0002);
        send_link_tlp(12'd1, 4, 1'b0);
        while (!cfg_memory_enable)
            @(posedge clk);
        check_value(cfg_bar0_base, BAR_BASE, "Integrated BAR0 programming");
        check_value(cfg_memory_enable, 1, "Integrated Memory Space Enable");
        check_value(next_rx_seq, 2, "Configuration request RX sequence");

        $display("TEST 2: Configuration Read returns checked CplD");
        make_cfg_tlp(1'b0, 8'h22, 6'h00, 4'hf, 0);
        send_link_tlp(12'd2, 3, 1'b0);
        wait_completions(1);
        check_value(out_tlp_len, 4, "Configuration CplD DWORD length");
        check_value(out_tlp[0][31:24], 8'h4a, "Configuration CplD Fmt/Type");
        check_value(out_tlp[0][9:0], 1, "Configuration CplD Length");
        check_value(out_tlp[1], 32'h0000_0004,
                    "Configuration CplD Completer/Status/Byte Count");
        check_value(out_tlp[2], 32'hf000_2200,
                    "Configuration CplD Requester/Tag/Lower Address");
        check_value(out_tlp[3], 32'he001_f1e0, "Device/Vendor ID payload");
        acknowledge_completion();

        $display("TEST 3: posted Memory Write through Data Link");
        make_mem_tlp(1'b1, 10'd4, 8'h30, BAR_BASE + 32'h10);
        send_link_tlp(12'd3, 7, 1'b0);
        wait_naks(0);
        while (next_rx_seq != 4)
            @(posedge clk);
        repeat (12) @(posedge clk);
        check_value(dllp_ack_count, 4, "ACKs for four valid requests");
        check_value(error_valid, 0, "No endpoint error after Memory Write");

        $display("TEST 4: corrupted Memory Read, NAK and exact-once retry");
        make_mem_tlp(1'b0, 10'd4, 8'h33, BAR_BASE + 32'h10);
        send_link_tlp(12'd4, 3, 1'b1);
        wait_naks(1);
        check_value(lcrc_error_count, 1, "Integrated LCRC error count");
        check_value(last_rx_acknak_seq, 12'd3, "NAK acknowledges last good TLP");
        check_value(next_rx_seq, 4, "Corrupted request does not advance RX");
        check_value(completion_count, 1, "Corrupted read returns no CplD");

        link_tx_ready = 1'b0;
        send_link_tlp(12'd4, 3, 1'b0);
        while (!link_tx_valid)
            @(posedge clk);
        check_value(link_tx_sop, 1, "Completion starts with SOP");
        check_value(link_tx_data, 16'h0001, "Completion uses next TX sequence");
        repeat (4) begin
            @(posedge clk);
            check_value(link_tx_valid, 1, "Link valid held under backpressure");
            check_value(link_tx_sop, 1, "Link SOP held under backpressure");
            check_value(link_tx_data, 16'h0001,
                        "Link sequence stable under backpressure");
        end
        @(negedge clk);
        link_tx_ready = 1'b1;
        wait_completions(2);

        check_value(out_tlp_len, 7, "Memory CplD DWORD length");
        check_value(out_tlp[0][31:24], 8'h4a, "Memory CplD Fmt/Type");
        check_value(out_tlp[0][9:0], 4, "Memory CplD Length");
        check_value(out_tlp[1][11:0], 12'd16, "Memory CplD Byte Count");
        check_value(out_tlp[2], 32'hf000_3310,
                    "Memory CplD Requester/Tag/Lower Address");
        for (i = 0; i < 4; i = i + 1)
            check_value(out_tlp[i+3], 32'hc500_0000 | i,
                        "Memory CplD read-back data");
        check_value(completion_count, 2, "Retried request completes exactly once");
        check_value(next_rx_seq, 5, "Retried request advances RX once");
        acknowledge_completion();
        check_value(retry_occupancy, 0, "All integrated completions ACKed");
        check_value(dut_code_errors, 0, "No PCS code errors");
        check_value(dut_disp_errors, 0, "No PCS disparity errors");
        check_value(dut_frame_errors, 0, "No PCS framing errors");
        check_value(dut_overflows, 0, "No PCS receive overflow");
        check_value(dut_underflows, 0, "No PCS transmit underflow");
        check_value(credit_cplh, 0, "Both completion header credits consumed");
        check_value(credit_cpld, 0, "Both completion data credits consumed");

        $display("TEST 5: serial bit error, COM realignment and traffic recovery");
        saved_code_errors = dut_code_errors;
        saved_disp_errors = dut_disp_errors;
        saved_lock_count = dut_pma_lock_count;
        @(negedge bit_clk);
        host_to_dut_error = 1'b1;
        @(negedge bit_clk);
        host_to_dut_error = 1'b0;
        wait_serial_links_down();
        wait_serial_links_up();
        check_value(serial_error_injections, 1, "Serial bit-error injection count");
        if (dut_code_errors + dut_disp_errors <=
            saved_code_errors + saved_disp_errors) begin
            $error("Serial bit error was not detected by the PCS");
            errors = errors + 1;
        end
        if (dut_pma_lock_count <= saved_lock_count) begin
            $error("PMA did not relock after serial bit error");
            errors = errors + 1;
        end
        recover_data_link_after_retrain(1'b1);
        make_mem_tlp(1'b0, 10'd4, 8'h34, BAR_BASE + 32'h10);
        send_link_tlp(12'd0, 3, 1'b0);
        wait_completions(3);
        check_value(out_tlp_len, 7, "Post-bit-error CplD DWORD length");
        check_value(out_tlp[2], 32'hf000_3410,
                    "Post-bit-error CplD Requester/Tag/Lower Address");
        for (i = 0; i < 4; i = i + 1)
            check_value(out_tlp[i+3], 32'hc500_0000 | i,
                        "Post-bit-error CplD payload");
        acknowledge_completion();

        $display("TEST 6: one-bit channel slip, explicit realignment and recovery");
        saved_lock_count = dut_pma_lock_count;
        @(negedge bit_clk);
        host_to_dut_slip = 1'b1;
        @(negedge bit_clk);
        host_to_dut_slip = 1'b0;
        // An idle-stream slip need not create an 8b/10b code or disparity
        // error. Exercise the separate explicit fault-management recovery
        // request rather than claiming autonomous detection of every slip.
        @(negedge clk);
        dut_retrain = 1'b1;
        dut_realign = 1'b1;
        @(negedge clk);
        dut_retrain = 1'b0;
        dut_realign = 1'b0;
        wait_serial_links_down();
        wait_serial_links_up();
        check_value(serial_slip_injections, 1, "Serial bit-slip injection count");
        if (dut_pma_lock_count <= saved_lock_count) begin
            $error("PMA did not relock after channel bit slip");
            errors = errors + 1;
        end
        recover_data_link_after_retrain(1'b0);
        make_mem_tlp(1'b0, 10'd4, 8'h35, BAR_BASE + 32'h10);
        send_link_tlp(12'd0, 3, 1'b0);
        wait_completions(4);
        check_value(out_tlp[2], 32'hf000_3510,
                    "Post-slip CplD Requester/Tag/Lower Address");
        for (i = 0; i < 4; i = i + 1)
            check_value(out_tlp[i+3], 32'hc500_0000 | i,
                        "Post-slip CplD payload");
        acknowledge_completion();
        check_value(retry_occupancy, 0, "All serial completions ACKed");
        check_value(dut_overflows, 0, "No serial PCS receive overflow");
        check_value(dut_underflows, 0, "No serial PCS transmit underflow");

        if (errors == 0) begin
            $display("PASS: all integrated serial endpoint tests passed");
            $finish;
        end else begin
            $fatal(1, "FAIL: %0d integrated serial endpoint test errors", errors);
        end
    end

    initial begin
        #2000000;
        $fatal(1, "FAIL: global integrated endpoint test timeout");
    end

endmodule

`timescale 1ns/1ps

module tb_pcie_pcs;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic enable = 1'b0;
    always #5 clk = ~clk;

    logic a_retrain, b_retrain;
    logic a_tx_valid, b_tx_valid;
    logic [9:0] a_tx_code, b_tx_code;
    logic inject_bad_code;
    logic [9:0] injected_code;
    logic b_rx_valid;
    logic [9:0] b_rx_code;

    logic a_dl_tx_valid, a_dl_tx_ready, a_dl_tx_eop;
    logic [15:0] a_dl_tx_data;
    logic b_dl_rx_valid, b_dl_rx_ready, b_dl_rx_sop, b_dl_rx_eop;
    logic [15:0] b_dl_rx_data;

    logic a_link_up, b_link_up, a_aligned, b_aligned;
    logic [2:0] a_state, b_state;
    logic [7:0] a_rx_link, b_rx_link;
    logic [4:0] a_rx_lane, b_rx_lane;
    logic [31:0] a_ts1_sent, a_ts2_sent, b_ts1_sent, b_ts2_sent;
    logic [31:0] a_code_errors, b_code_errors;
    logic [31:0] a_disp_errors, b_disp_errors;
    logic [31:0] a_frame_errors, b_frame_errors;
    logic [31:0] a_overflows, b_overflows;
    logic [31:0] a_underflows, b_underflows;

    logic b_to_a_tx_valid;
    logic [9:0] b_to_a_rx_code;

    // Unused return-path stream is tied off; training and recovery remain
    // fully bidirectional through the two PCS instances.
    logic b_dl_tx_ready;
    logic a_dl_rx_valid, a_dl_rx_sop, a_dl_rx_eop;
    logic [15:0] a_dl_rx_data;

    assign b_rx_valid = a_tx_valid;
    assign b_rx_code = inject_bad_code ? injected_code : a_tx_code;
    assign b_to_a_tx_valid = b_tx_valid;
    assign b_to_a_rx_code = b_tx_code;

    pcie_pcs a (
        .clk(clk), .rst_n(rst_n), .enable(enable), .retrain(a_retrain),
        .rx_code_valid(b_to_a_tx_valid), .rx_code(b_to_a_rx_code),
        .tx_code_valid(a_tx_valid), .tx_code(a_tx_code),
        .dl_tx_valid(a_dl_tx_valid), .dl_tx_ready(a_dl_tx_ready),
        .dl_tx_eop(a_dl_tx_eop), .dl_tx_data(a_dl_tx_data),
        .dl_rx_valid(a_dl_rx_valid), .dl_rx_ready(1'b1),
        .dl_rx_sop(a_dl_rx_sop), .dl_rx_eop(a_dl_rx_eop),
        .dl_rx_data(a_dl_rx_data),
        .link_up(a_link_up), .ltssm_state(a_state), .rx_aligned(a_aligned),
        .rx_link_number(a_rx_link), .rx_lane_number(a_rx_lane),
        .ts1_sent_count(a_ts1_sent), .ts2_sent_count(a_ts2_sent),
        .code_error_count(a_code_errors), .disparity_error_count(a_disp_errors),
        .framing_error_count(a_frame_errors), .rx_overflow_count(a_overflows),
        .tx_underflow_count(a_underflows)
    );

    pcie_pcs b (
        .clk(clk), .rst_n(rst_n), .enable(enable), .retrain(b_retrain),
        .rx_code_valid(b_rx_valid), .rx_code(b_rx_code),
        .tx_code_valid(b_tx_valid), .tx_code(b_tx_code),
        .dl_tx_valid(1'b0), .dl_tx_ready(b_dl_tx_ready),
        .dl_tx_eop(1'b0), .dl_tx_data(16'h0000),
        .dl_rx_valid(b_dl_rx_valid), .dl_rx_ready(b_dl_rx_ready),
        .dl_rx_sop(b_dl_rx_sop), .dl_rx_eop(b_dl_rx_eop),
        .dl_rx_data(b_dl_rx_data),
        .link_up(b_link_up), .ltssm_state(b_state), .rx_aligned(b_aligned),
        .rx_link_number(b_rx_link), .rx_lane_number(b_rx_lane),
        .ts1_sent_count(b_ts1_sent), .ts2_sent_count(b_ts2_sent),
        .code_error_count(b_code_errors), .disparity_error_count(b_disp_errors),
        .framing_error_count(b_frame_errors), .rx_overflow_count(b_overflows),
        .tx_underflow_count(b_underflows)
    );

    // A separately clocked protocol monitor observes A's transmitted symbols.
    logic [7:0] mon_data;
    logic mon_k, mon_invalid, mon_disparity, mon_rd;
    logic [4:0] mon_ts_pos;
    logic [7:0] mon_ts_id;
    logic mon_ts_valid;
    integer mon_com_count = 0;
    integer mon_ts1_count = 0;
    integer mon_ts2_count = 0;
    integer mon_stp_count = 0;
    integer mon_end_count = 0;

    pcie_8b10b_decoder monitor_decoder (
        .clk(clk), .reset(!rst_n), .enable(a_tx_valid),
        .rx_code(a_tx_code), .data_out(mon_data), .k_out(mon_k),
        .code_invalid(mon_invalid), .disparity_error(mon_disparity),
        .rd_out(mon_rd)
    );

    always @(posedge clk) begin
        if (!rst_n || !enable) begin
            mon_ts_pos = 0;
            mon_ts_valid = 0;
        end else if (a_tx_valid) begin
            if (mon_invalid || mon_disparity) begin
                $display("FAIL: PCS A emitted an invalid/disparity-error code");
                $finish;
            end
            if (mon_k && (mon_data == 8'hbc)) begin
                mon_com_count = mon_com_count + 1;
                mon_ts_pos = 1;
                mon_ts_valid = 1;
            end else if ((mon_ts_pos != 0) && (mon_ts_pos <= 15)) begin
                if (mon_ts_pos == 6) begin
                    mon_ts_id = mon_data;
                    if ((mon_data != 8'h4a) && (mon_data != 8'h45))
                        mon_ts_valid = 0;
                end else if ((mon_ts_pos >= 7) && (mon_data != mon_ts_id)) begin
                    mon_ts_valid = 0;
                end
                if (mon_ts_pos == 15) begin
                    if (mon_ts_valid && (mon_ts_id == 8'h4a) &&
                        (mon_data == 8'h4a))
                        mon_ts1_count = mon_ts1_count + 1;
                    if (mon_ts_valid && (mon_ts_id == 8'h45) &&
                        (mon_data == 8'h45))
                        mon_ts2_count = mon_ts2_count + 1;
                    mon_ts_pos = 0;
                    mon_ts_valid = 0;
                end else begin
                    mon_ts_pos = mon_ts_pos + 1;
                end
            end
            if ((a_state == 3) && mon_k && (mon_data == 8'hfb))
                mon_stp_count = mon_stp_count + 1;
            if ((a_state == 3) && mon_k && (mon_data == 8'hfd))
                mon_end_count = mon_end_count + 1;
        end
    end

    logic [15:0] expected_data [0:63];
    logic expected_sop [0:63];
    logic expected_eop [0:63];
    integer expected_write = 0;
    integer received_count = 0;

    always @(posedge clk) begin
        if (rst_n && b_dl_rx_valid && b_dl_rx_ready) begin
            if (expected_write == received_count) begin
                $display("FAIL: Unexpected PCS receive halfword %04x", b_dl_rx_data);
                $finish;
            end
            if ((b_dl_rx_data !== expected_data[received_count]) ||
                (b_dl_rx_sop !== expected_sop[received_count]) ||
                (b_dl_rx_eop !== expected_eop[received_count])) begin
                $display("FAIL: PCS receive index=%0d data=%04x SOP/EOP=%0b/%0b",
                         received_count, b_dl_rx_data, b_dl_rx_sop, b_dl_rx_eop);
                $display("expected data=%04x SOP/EOP=%0b/%0b",
                         expected_data[received_count], expected_sop[received_count],
                         expected_eop[received_count]);
                $finish;
            end
            received_count = received_count + 1;
        end
    end

    task automatic expect_half(input logic [15:0] data, input logic eop);
        begin
            expected_data[expected_write] = data;
            expected_sop[expected_write] = (expected_write == 0) ||
                                           expected_eop[expected_write-1];
            expected_eop[expected_write] = eop;
            expected_write = expected_write + 1;
        end
    endtask

    task automatic send_a_half(input logic [15:0] data, input logic eop);
        logic accepted;
        begin
            accepted = 1'b0;
            @(negedge clk);
            a_dl_tx_valid = 1'b1;
            a_dl_tx_data = data;
            a_dl_tx_eop = eop;
            while (!accepted) begin
                @(posedge clk);
                if (a_dl_tx_ready)
                    accepted = 1'b1;
            end
            #1;
            a_dl_tx_valid = 1'b0;
            a_dl_tx_eop = 1'b0;
        end
    endtask

    task automatic wait_received(input integer target);
        integer timeout;
        begin
            timeout = 0;
            while ((received_count < target) && (timeout < 1000)) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            if (received_count != target) begin
                $display("FAIL: PCS receive timeout got=%0d expected=%0d",
                         received_count, target);
                $finish;
            end
        end
    endtask

    task automatic wait_links_up;
        integer timeout;
        begin
            timeout = 0;
            while (!(a_link_up && b_link_up && a_aligned && b_aligned) &&
                   (timeout < 1500)) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            if (!(a_link_up && b_link_up && a_aligned && b_aligned)) begin
                $display("FAIL: PCS training timeout A=%0d B=%0d aligned=%0b/%0b",
                         a_state, b_state, a_aligned, b_aligned);
                $finish;
            end
        end
    endtask

    task automatic wait_links_down;
        integer timeout;
        begin
            timeout = 0;
            while ((a_link_up || b_link_up) && (timeout < 500)) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            if (a_link_up || b_link_up) begin
                $display("FAIL: PCS did not enter recovery");
                $finish;
            end
        end
    endtask

    logic [15:0] stalled_data;
    logic stalled_sop;
    logic stalled_eop;
    integer k;
    integer saved_code_errors;

    initial begin
        a_retrain = 1'b0;
        b_retrain = 1'b0;
        inject_bad_code = 1'b0;
        injected_code = 10'h000;
        a_dl_tx_valid = 1'b0;
        a_dl_tx_eop = 1'b0;
        a_dl_tx_data = 0;
        b_dl_rx_ready = 1'b1;
        mon_ts_pos = 0;
        mon_ts_valid = 0;

        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        enable = 1'b1;
        wait_links_up();

        if ((mon_com_count < 8) || (mon_ts1_count < 4) ||
            (mon_ts2_count < 4) || (a_ts1_sent < 4) || (a_ts2_sent < 4) ||
            (b_ts1_sent < 4) || (b_ts2_sent < 4)) begin
            $display("FAIL: TS1/TS2 ordered-set counts are insufficient");
            $finish;
        end
        if ((a_rx_link != 0) || (b_rx_link != 0) ||
            (a_rx_lane != 0) || (b_rx_lane != 0)) begin
            $display("FAIL: Training link/lane fields decoded incorrectly");
            $finish;
        end
        $display("PASS: COM alignment, TS1/TS2 exchange and abstract LTSSM");

        expect_half(16'h0000, 1'b0);
        expect_half(16'h1234, 1'b0);
        expect_half(16'habcd, 1'b0);
        expect_half(16'h55aa, 1'b1);
        send_a_half(16'h0000, 1'b0);
        send_a_half(16'h1234, 1'b0);
        send_a_half(16'habcd, 1'b0);
        send_a_half(16'h55aa, 1'b1);
        wait_received(4);
        if ((mon_stp_count != 1) || (mon_end_count != 1)) begin
            $display("FAIL: STP/END count mismatch STP=%0d END=%0d",
                     mon_stp_count, mon_end_count);
            $finish;
        end
        $display("PASS: STP/END TLP framing and byte-lane loopback");

        // Backpressure must hold the Data Link-facing head stable while later
        // halfwords continue into the bounded PCS FIFO.
        b_dl_rx_ready = 1'b0;
        expect_half(16'h0001, 1'b0);
        expect_half(16'h2345, 1'b0);
        expect_half(16'h6789, 1'b0);
        expect_half(16'hbcde, 1'b1);
        send_a_half(16'h0001, 1'b0);
        send_a_half(16'h2345, 1'b0);
        send_a_half(16'h6789, 1'b0);
        send_a_half(16'hbcde, 1'b1);
        k = 0;
        while (!b_dl_rx_valid && (k < 100)) begin
            @(negedge clk);
            k = k + 1;
        end
        if (!b_dl_rx_valid) begin
            $display("FAIL: No PCS output appeared for backpressure test");
            $finish;
        end
        stalled_data = b_dl_rx_data;
        stalled_sop = b_dl_rx_sop;
        stalled_eop = b_dl_rx_eop;
        repeat (5) begin
            @(negedge clk);
            if (!b_dl_rx_valid || (b_dl_rx_data !== stalled_data) ||
                (b_dl_rx_sop !== stalled_sop) ||
                (b_dl_rx_eop !== stalled_eop)) begin
                $display("FAIL: PCS receive output changed under backpressure");
                $finish;
            end
        end
        b_dl_rx_ready = 1'b1;
        wait_received(8);
        $display("PASS: PCS receive FIFO and backpressure stability");

        expect_half(16'h0002, 1'b0);
        expect_half(16'h0f0f, 1'b1);
        send_a_half(16'h0002, 1'b0);
        send_a_half(16'h0f0f, 1'b1);
        expect_half(16'h0003, 1'b0);
        expect_half(16'hf00d, 1'b0);
        expect_half(16'hc001, 1'b1);
        send_a_half(16'h0003, 1'b0);
        send_a_half(16'hf00d, 1'b0);
        send_a_half(16'hc001, 1'b1);
        wait_received(13);
        if ((mon_stp_count != 4) || (mon_end_count != 4)) begin
            $display("FAIL: Consecutive frame boundary count mismatch");
            $finish;
        end
        $display("PASS: Consecutive framed transfers");

        saved_code_errors = b_code_errors;
        @(negedge clk);
        inject_bad_code = 1'b1;
        injected_code = 10'h000;
        @(negedge clk);
        inject_bad_code = 1'b0;
        wait_links_down();
        if (b_code_errors <= saved_code_errors) begin
            $display("FAIL: Invalid injected line code was not counted");
            $finish;
        end
        wait_links_up();
        $display("PASS: Invalid-code recovery and bidirectional retraining");

        @(negedge clk);
        a_retrain = 1'b1;
        @(negedge clk);
        a_retrain = 1'b0;
        wait_links_down();
        wait_links_up();

        expect_half(16'h0004, 1'b0);
        expect_half(16'hbeef, 1'b1);
        send_a_half(16'h0004, 1'b0);
        send_a_half(16'hbeef, 1'b1);
        wait_received(15);
        if ((a_code_errors != 0) || (a_disp_errors != 0) ||
            (b_disp_errors != 0) || (a_frame_errors != 0) ||
            (b_frame_errors != 0) || (a_overflows != 0) ||
            (b_overflows != 0) || (a_underflows != 0) ||
            (b_underflows != 0)) begin
            $display("FAIL: Unexpected PCS error counter at end of test");
            $finish;
        end
        $display("PASS: Explicit retrain and post-recovery traffic");
        $display("PASS: all PCS directed tests passed");
        $finish;
    end

    initial begin
        #500000;
        $display("FAIL: PCS testbench timeout");
        $finish;
    end
endmodule

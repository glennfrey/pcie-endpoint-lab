`timescale 1ns/1ps

module tb_pcie_pma;
    logic clk = 1'b0;
    logic bit_clk = 1'b0;
    logic rst_n = 1'b0;
    always #50 clk = ~clk;
    always #5 bit_clk = ~bit_clk;

    logic source_valid;
    logic [7:0] source_data;
    logic source_k;
    logic [9:0] source_code;
    logic source_rd;
    logic source_invalid_k;
    logic realign;

    logic serial_tx;
    logic channel_bit;
    logic inject_error, inject_slip;
    logic [31:0] error_injections, slip_injections;
    logic rx_valid, rx_locked;
    logic [9:0] rx_code;
    logic [3:0] rx_bit_offset;
    logic [31:0] rx_lock_count;
    logic [9:0] observed_tx_code = 0;
    logic tx_bit_order_checked = 1'b0;

    // Observe only the external serial pin after the first transmitter start.
    // The first post-reset COM has the known RD-negative encoding 10'h17c.
    initial begin : check_serial_bit_order
        integer bit_index;
        wait (rst_n === 1'b1);
        @(posedge pma.tx_active);
        for (bit_index = 0; bit_index < 10; bit_index = bit_index + 1) begin
            #1;
            observed_tx_code[bit_index] = serial_tx;
            if (bit_index != 9)
                @(negedge bit_clk);
        end
        if (observed_tx_code !== 10'h17c)
            $fatal(1, "FAIL: serial COM bits got=%03x expected=17c",
                   observed_tx_code);
        tx_bit_order_checked = 1'b1;
    end

    pcie_8b10b_encoder source_encoder (
        .clk(clk), .reset(!rst_n), .enable(source_valid),
        .data_in(source_data), .k_in(source_k), .code_out(source_code),
        .rd_out(source_rd), .invalid_k(source_invalid_k)
    );

    pcie_pma_behavioral pma (
        .tx_clk(clk), .bit_clk(bit_clk), .rst_n(rst_n),
        .tx_code_valid(source_valid), .tx_code(source_code),
        .tx_serial(serial_tx), .rx_serial(channel_bit), .realign(realign),
        .rx_code_valid(rx_valid), .rx_code(rx_code), .rx_locked(rx_locked),
        .rx_bit_offset(rx_bit_offset), .rx_lock_count(rx_lock_count)
    );

    pcie_serial_channel_behavioral channel (
        .bit_clk(bit_clk), .rst_n(rst_n), .tx_bit(serial_tx),
        .rx_bit(channel_bit), .inject_bit_error(inject_error),
        .inject_bit_slip(inject_slip),
        .bit_error_injection_count(error_injections),
        .bit_slip_injection_count(slip_injections)
    );

    logic [9:0] expected_code [0:4095];
    integer expected_write = 0;
    integer received_count = 0;
    logic checking = 1'b0;
    logic compare_enable = 1'b0;

    // The queue uses accepted source symbols, while the receiver is sampled
    // once per symbol clock. Registered channel latency is intentionally not
    // a multiple of ten bit positions relative to the initial free-running RX.
    always @(posedge clk) begin
        if (!rst_n) begin
            expected_write = 0;
            received_count = 0;
        end else if (checking) begin
            if (source_valid) begin
                expected_code[expected_write] = source_code;
                expected_write = expected_write + 1;
            end
            if (rx_valid && compare_enable) begin
                if (received_count >= expected_write) begin
                    $display("FAIL: Unexpected PMA code %03x", rx_code);
                    $fatal(1, "FAIL: behavioral PMA/channel regression");
                end
                if (rx_code !== expected_code[received_count]) begin
                    $display("FAIL: PMA code index=%0d got=%03x expected=%03x",
                             received_count, rx_code,
                             expected_code[received_count]);
                    $fatal(1, "FAIL: behavioral PMA/channel regression");
                end
                received_count = received_count + 1;
            end
        end
    end

    task automatic drive_symbol(input logic [7:0] data, input logic k);
        begin
            @(negedge clk);
            source_valid = 1'b1;
            source_data = data;
            source_k = k;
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
            if (received_count < target) begin
                $display("FAIL: PMA receive timeout got=%0d target=%0d",
                         received_count, target);
                $fatal(1, "FAIL: behavioral PMA/channel regression");
            end
        end
    endtask

    task automatic wait_locked;
        integer timeout;
        begin
            timeout = 0;
            while ((!rx_locked || !rx_valid) && (timeout < 100)) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            if (!rx_locked || !rx_valid) begin
                $display("FAIL: PMA did not reacquire COM lock");
                $fatal(1, "FAIL: behavioral PMA/channel regression");
            end
        end
    endtask

    integer i;
    integer initial_received;
    logic [31:0] saved_lock_count;

    initial begin
        source_valid = 1'b0;
        source_data = 8'hbc;
        source_k = 1'b1;
        realign = 1'b0;
        inject_error = 1'b0;
        inject_slip = 1'b0;

        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        checking = 1'b1;
        compare_enable = 1'b1;

        // Continuous COM establishes arbitrary-offset serial alignment.
        for (i = 0; i < 8; i = i + 1)
            drive_symbol(8'hbc, 1'b1);
        wait_locked();
        if (rx_lock_count == 0) begin
            $display("FAIL: PMA lock count did not advance");
            $fatal(1, "FAIL: behavioral PMA/channel regression");
        end
        if (!tx_bit_order_checked)
            $fatal(1, "FAIL: first COM serial bit-order check did not run");
        $display("PASS: first COM serial transmission is code[0] through code[9]");
        $display("PASS: serial COM acquisition with registered channel offset");

        // Exercise both data and control traffic through the serial bit stream.
        for (i = 0; i < 256; i = i + 1) begin
            drive_symbol(i[7:0], 1'b0);
            if ((i & 31) == 31)
                drive_symbol(8'hbc, 1'b1);
        end
        drive_symbol(8'hfb, 1'b1);
        drive_symbol(8'h55, 1'b0);
        drive_symbol(8'hfd, 1'b1);
        drive_symbol(8'hbc, 1'b1);
        initial_received = expected_write;
        wait_received(initial_received);
        if (received_count != initial_received) begin
            $display("FAIL: PMA initial loopback count mismatch");
            $fatal(1, "FAIL: behavioral PMA/channel regression");
        end
        $display("PASS: LSB-first serial loopback for 256 data symbols and controls");

        // Stop scoreboard checking while intentionally corrupting alignment.
        checking = 1'b0;
        compare_enable = 1'b0;
        source_data = 8'hbc;
        source_k = 1'b1;
        saved_lock_count = rx_lock_count;
        @(negedge bit_clk);
        inject_slip = 1'b1;
        @(negedge bit_clk);
        inject_slip = 1'b0;
        if (slip_injections != 1) begin
            $display("FAIL: Channel bit-slip injection was not counted");
            $fatal(1, "FAIL: behavioral PMA/channel regression");
        end
        @(negedge bit_clk);
        inject_error = 1'b1;
        @(negedge bit_clk);
        inject_error = 1'b0;
        if (error_injections != 1) begin
            $display("FAIL: Channel bit-error injection was not counted");
            $fatal(1, "FAIL: behavioral PMA/channel regression");
        end

        // A real receiver uses decoded errors to request this operation. The
        // isolated PMA test requests it explicitly and uses repeated COMs.
        @(negedge clk);
        realign = 1'b1;
        @(negedge clk);
        realign = 1'b0;
        wait_locked();
        if (rx_lock_count <= saved_lock_count) begin
            $display("FAIL: PMA did not report a new lock after bit slip");
            $fatal(1, "FAIL: behavioral PMA/channel regression");
        end
        $display("PASS: bit-error/slip injection and COM-based realignment");

        // Restart the scoreboard after recovery and prove post-slip data flow.
        // Drain the source-to-PMA pipeline on a known neutral test symbol.
        repeat (3) drive_symbol(8'h00, 1'b0);
        @(negedge clk);
        expected_write = 0;
        received_count = 0;
        checking = 1'b1;
        compare_enable = 1'b0;
        repeat (2) drive_symbol(8'h00, 1'b0);
        compare_enable = 1'b1;
        repeat (2) drive_symbol(8'h00, 1'b0);
        for (i = 0; i < 40; i = i + 1) begin
            drive_symbol((8'h80 + i), 1'b0);
            if ((i & 7) == 7)
                drive_symbol(8'hbc, 1'b1);
        end
        wait_received(expected_write);
        checking = 1'b0;
        compare_enable = 1'b0;
        source_valid = 1'b0;
        $display("PASS: post-recovery serial data integrity");
        $display("PASS: all behavioral PMA/channel directed tests passed");
        $finish;
    end

    initial begin
        #2000000;
        $display("FAIL: PMA testbench timeout");
        $fatal(1, "FAIL: behavioral PMA/channel regression");
    end
endmodule

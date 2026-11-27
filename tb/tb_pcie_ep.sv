`timescale 1ns/1ps

module tb_pcie_ep;
    localparam logic [31:0] BAR_BASE = 32'h1000_0000;
    localparam logic [31:0] BAR_MASK = 32'hffff_ff00;

    logic clk = 1'b0;
    logic rst_n;
    logic rx_valid, rx_ready, rx_sop, rx_eop;
    logic [31:0] rx_data;
    logic tx_valid, tx_ready, tx_sop, tx_eop;
    logic [31:0] tx_data;
    logic cfg_memory_enable;
    logic [31:0] cfg_bar0_base, cfg_bar0_mask;
    logic [15:0] cfg_completer_id;
    logic fc_update_valid;
    logic [7:0] fc_update_cplh;
    logic [15:0] fc_update_cpld;
    logic error_valid;
    logic [3:0] error_code;
    logic [7:0] credit_cplh;
    logic [15:0] credit_cpld;

    logic [31:0] stimulus [0:63];
    logic [31:0] observed [0:63];
    integer observed_len;
    logic completion_seen;
    logic error_seen;
    logic [3:0] observed_error;
    integer errors = 0;
    integer i;

    pcie_ep_top #(.CPLH_INIT(2), .CPLD_INIT(128)) dut (
        .clk(clk), .rst_n(rst_n),
        .rx_valid(rx_valid), .rx_ready(rx_ready), .rx_sop(rx_sop),
        .rx_eop(rx_eop), .rx_data(rx_data),
        .tx_valid(tx_valid), .tx_ready(tx_ready), .tx_sop(tx_sop),
        .tx_eop(tx_eop), .tx_data(tx_data),
        .cfg_memory_enable(cfg_memory_enable),
        .cfg_bar0_base(cfg_bar0_base), .cfg_bar0_mask(cfg_bar0_mask),
        .cfg_completer_id(cfg_completer_id),
        .fc_update_valid(fc_update_valid),
        .fc_update_cplh(fc_update_cplh), .fc_update_cpld(fc_update_cpld),
        .error_valid(error_valid), .error_code(error_code),
        .credit_cplh(credit_cplh), .credit_cpld(credit_cpld)
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (!rst_n) begin
            observed_len   <= 0;
            completion_seen<= 1'b0;
            error_seen     <= 1'b0;
            observed_error <= 0;
        end else begin
            if (tx_valid && tx_ready) begin
                if (tx_sop)
                    observed_len = 0;
                observed[observed_len] <= tx_data;
                observed_len = observed_len + 1;
                if (tx_eop)
                    completion_seen <= 1'b1;
            end
            if (error_valid) begin
                error_seen     <= 1'b1;
                observed_error <= error_code;
            end
        end
    end

    task automatic clear_observers;
        begin
            completion_seen = 1'b0;
            error_seen      = 1'b0;
            observed_error  = 0;
            observed_len    = 0;
        end
    endtask

    task automatic send_packet(input integer count);
        integer n;
        begin
            for (n = 0; n < count; n = n + 1) begin
                @(negedge clk);
                rx_valid = 1'b1;
                rx_sop   = (n == 0);
                rx_eop   = (n == count-1);
                rx_data  = stimulus[n];
                @(posedge clk);
                while (!rx_ready)
                    @(posedge clk);
            end
            @(negedge clk);
            rx_valid = 1'b0;
            rx_sop   = 1'b0;
            rx_eop   = 1'b0;
            rx_data  = 0;
        end
    endtask

    task automatic make_request(
        input logic is_write,
        input logic [9:0] length,
        input logic [15:0] requester,
        input logic [7:0] tag,
        input logic [31:0] address
    );
        begin
            stimulus[0] = 0;
            stimulus[0][31:29] = is_write ? 3'b010 : 3'b000;
            stimulus[0][28:24] = 5'b00000;
            stimulus[0][9:0]   = length;
            stimulus[1] = {requester, tag, 4'hf, 4'hf};
            stimulus[2] = address;
        end
    endtask

    task automatic wait_for_completion;
        integer timeout;
        begin
            timeout = 0;
            while (!completion_seen && timeout < 100) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            if (!completion_seen) begin
                $error("Timeout waiting for completion");
                errors = errors + 1;
            end
        end
    endtask

    task automatic wait_for_error(input logic [3:0] expected);
        integer timeout;
        begin
            timeout = 0;
            while (!error_seen && timeout < 30) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            if (!error_seen || observed_error != expected) begin
                $error("Expected error %0d, seen=%0b code=%0d",
                       expected, error_seen, observed_error);
                errors = errors + 1;
            end
        end
    endtask

    task automatic check_equal(
        input logic [31:0] actual,
        input logic [31:0] expected,
        input string label
    );
        begin
            if (actual !== expected) begin
                $error("%s: actual=%08x expected=%08x", label, actual, expected);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        rst_n = 1'b0;
        rx_valid = 0; rx_sop = 0; rx_eop = 0; rx_data = 0;
        tx_ready = 1'b1;
        cfg_memory_enable = 1'b1;
        cfg_bar0_base = BAR_BASE;
        cfg_bar0_mask = BAR_MASK;
        cfg_completer_id = 16'h10ee;
        fc_update_valid = 0;
        fc_update_cplh = 0;
        fc_update_cpld = 0;
        clear_observers();

        repeat (4) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        // Test 1: four-DW posted write followed by a read and CplD.
        $display("TEST 1: MWr followed by MRd/CplD");
        make_request(1'b1, 4, 16'h1234, 8'ha5, BAR_BASE + 32'h10);
        stimulus[3] = 32'h1111_0000;
        stimulus[4] = 32'h2222_0001;
        stimulus[5] = 32'h3333_0002;
        stimulus[6] = 32'h4444_0003;
        send_packet(7);
        repeat (3) @(posedge clk);

        make_request(1'b0, 4, 16'h1234, 8'ha5, BAR_BASE + 32'h10);
        send_packet(3);
        wait_for_completion();
        check_equal(observed_len, 7, "Completion packet length");
        check_equal(observed[0][31:29], 3'b010, "CplD Fmt");
        check_equal(observed[0][28:24], 5'b01010, "Completion Type");
        check_equal(observed[0][9:0], 4, "Completion Length");
        check_equal(observed[1][31:16], 16'h10ee, "Completer ID");
        check_equal(observed[1][11:0], 16, "Byte Count");
        check_equal(observed[2][31:16], 16'h1234, "Requester ID");
        check_equal(observed[2][15:8], 8'ha5, "Completion Tag");
        for (i = 0; i < 4; i = i + 1)
            check_equal(observed[i+3], stimulus[i+3], "Completion payload");

        // Test 2: TX must hold the current beat stable under backpressure.
        $display("TEST 2: TX backpressure");
        clear_observers();
        make_request(1'b0, 1, 16'h0001, 8'h5a, BAR_BASE + 32'h10);
        tx_ready = 1'b0;
        send_packet(3);
        wait (tx_valid);
        check_equal(tx_data[9:0], 1, "Header while stalled");
        repeat (4) begin
            logic [31:0] held_data;
            logic held_sop, held_eop;
            held_data = tx_data;
            held_sop  = tx_sop;
            held_eop  = tx_eop;
            @(posedge clk);
            #1;
            check_equal(tx_data, held_data, "Stable data under backpressure");
            check_equal({30'b0,tx_sop,tx_eop}, {30'b0,held_sop,held_eop},
                        "Stable framing under backpressure");
        end
        @(negedge clk);
        tx_ready = 1'b1;
        wait_for_completion();
        check_equal(observed[3], 32'h1111_0000, "Backpressured read data");
        check_equal(credit_cplh, 0, "Credits consumed by two completions");

        // Test 3: no completion may launch without credits; UpdateFC resumes it.
        $display("TEST 3: completion credit gate and UpdateFC");
        clear_observers();
        make_request(1'b0, 1, 16'h0002, 8'h6b, BAR_BASE + 32'h14);
        send_packet(3);
        repeat (5) @(posedge clk);
        if (tx_valid || completion_seen) begin
            $error("Completion transmitted without a header credit");
            errors = errors + 1;
        end
        @(negedge clk);
        fc_update_valid = 1'b1;
        fc_update_cplh  = 1;
        fc_update_cpld  = 4;
        @(negedge clk);
        fc_update_valid = 1'b0;
        fc_update_cplh  = 0;
        fc_update_cpld  = 0;
        wait_for_completion();
        check_equal(observed[3], 32'h2222_0001, "Read after credit update");

        // Test 4: BAR miss is reported and does not produce a completion.
        $display("TEST 4: BAR miss");
        clear_observers();
        make_request(1'b0, 1, 16'h0003, 8'h70, BAR_BASE + 32'h100);
        send_packet(3);
        wait_for_error(5);
        repeat (5) @(posedge clk);
        if (completion_seen) begin
            $error("Unexpected completion for BAR miss");
            errors = errors + 1;
        end

        // Test 5: declared MWr length must equal actual payload length.
        $display("TEST 5: malformed write length");
        clear_observers();
        make_request(1'b1, 2, 16'h0004, 8'h71, BAR_BASE + 32'h20);
        stimulus[3] = 32'hdead_beef;
        send_packet(4);
        wait_for_error(3);

        // Test 6: disabled Memory Space must reject the request.
        $display("TEST 6: Memory Space Enable");
        clear_observers();
        cfg_memory_enable = 1'b0;
        make_request(1'b0, 1, 16'h0005, 8'h72, BAR_BASE + 32'h14);
        send_packet(3);
        wait_for_error(6);
        cfg_memory_enable = 1'b1;

        // Test 7: overflow on EOP must return to RX, then legal traffic recovers.
        $display("TEST 7: overflow-at-EOP recovery");
        clear_observers();
        make_request(1'b1, 32, 16'h0006, 8'h73, BAR_BASE);
        for (i = 0; i < 33; i = i + 1)
            stimulus[i+3] = 32'ha500_0000 + i;
        send_packet(36); // One payload DWORD beyond the declared length.
        wait_for_error(2);

        clear_observers();
        make_request(1'b1, 1, 16'h0007, 8'h74, BAR_BASE + 32'h30);
        stimulus[3] = 32'hcafe_f00d;
        send_packet(4);
        @(negedge clk);
        fc_update_valid = 1'b1;
        fc_update_cplh  = 1;
        fc_update_cpld  = 4;
        @(negedge clk);
        fc_update_valid = 1'b0;
        fc_update_cplh  = 0;
        fc_update_cpld  = 0;
        make_request(1'b0, 1, 16'h0007, 8'h74, BAR_BASE + 32'h30);
        send_packet(3);
        wait_for_completion();
        check_equal(observed[3], 32'hcafe_f00d, "Legal request after overflow");

        if (errors == 0)
            $display("PASS: all directed tests passed");
        else
            $fatal(1, "FAIL: %0d checks failed", errors);
        $finish;
    end

    initial begin
        #20000;
        $fatal(1, "Global testbench timeout");
    end
endmodule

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
    logic [11:0] fc_update_cpld;
    logic error_valid;
    logic [3:0] error_code;
    logic [7:0] credit_cplh;
    logic [11:0] credit_cpld;

    logic [31:0] stimulus [0:63];
    logic [31:0] observed [0:63];
    integer observed_len;
    logic completion_seen;
    logic error_seen;
    logic [3:0] observed_error;
    integer errors = 0;
    integer i;

    pcie_ep_top #(.CPLH_INIT(2), .CPLD_INIT(2)) dut (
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
            stimulus[1] = {requester, tag, (length == 1) ? 4'h0 : 4'hf, 4'hf};
            stimulus[2] = address;
        end
    endtask

    task automatic make_cfg_request(
        input logic is_write,
        input logic [15:0] requester,
        input logic [7:0] tag,
        input logic [7:0] bus_number,
        input logic [4:0] device_number,
        input logic [2:0] function_number,
        input logic [5:0] register_number,
        input logic [3:0] first_be,
        input logic [31:0] write_data
    );
        begin
            stimulus[0] = 0;
            stimulus[0][31:29] = is_write ? 3'b010 : 3'b000;
            stimulus[0][28:24] = 5'b00100;
            stimulus[0][9:0]   = 10'd1;
            stimulus[1] = {requester, tag, 4'h0, first_be};
            stimulus[2] = {bus_number, device_number, function_number,
                           4'h0, 4'h0, register_number, 2'b00};
            stimulus[3] = write_data;
        end
    endtask

    task automatic cfg_write(
        input logic [5:0] register_number,
        input logic [31:0] write_data,
        input logic [3:0] first_be
    );
        begin
            make_cfg_request(1'b1, 16'hf000, 8'h00, 8'h00, 5'h00, 3'h0,
                             register_number, first_be, write_data);
            send_packet(4);
            repeat (2) @(posedge clk);
            @(negedge clk); // Sample after the CFG_WRITE nonblocking updates.
        end
    endtask

    task automatic cfg_read(
        input logic [15:0] requester,
        input logic [7:0] tag,
        input logic [5:0] register_number,
        input logic [3:0] first_be
    );
        begin
            clear_observers();
            make_cfg_request(1'b0, requester, tag, 8'h00, 5'h00, 3'h0,
                             register_number, first_be, 32'b0);
            send_packet(3);
            wait_for_completion();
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

    task automatic update_fc_limits(
        input logic [7:0] new_cplh_limit,
        input logic [11:0] new_cpld_limit
    );
        begin
            @(negedge clk);
            fc_update_valid = 1'b1;
            fc_update_cplh  = new_cplh_limit;
            fc_update_cpld  = new_cpld_limit;
            @(negedge clk);
            fc_update_valid = 1'b0;
            fc_update_cplh  = 0;
            fc_update_cpld  = 0;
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
        fc_update_valid = 0;
        fc_update_cplh = 0;
        fc_update_cpld = 0;
        clear_observers();

        repeat (4) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        // Enumerate through posted Type 0 configuration writes. Memory Space
        // Enable and BAR0 are no longer forced by the testbench.
        cfg_write(6'h04, BAR_BASE, 4'hf);
        cfg_write(6'h01, 32'h0000_0002, 4'h1);
        check_equal(cfg_bar0_base, BAR_BASE, "Initial BAR0 programming");
        check_equal({31'b0, cfg_memory_enable}, 32'h1,
                    "Initial Memory Space Enable");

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
        check_equal(observed[1][31:16], 16'h0000, "Completer ID");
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
        check_equal(credit_cplh, 0, "Header credits consumed by two completions");
        check_equal({20'b0, credit_cpld}, 0,
                    "4-DW and 1-DW completions each consume one data credit");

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
        fc_update_cplh  = 3; // New cumulative limits, not incremental credits.
        fc_update_cpld  = 3;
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
        cfg_write(6'h01, 32'h0000_0000, 4'h1);
        clear_observers();
        make_request(1'b0, 1, 16'h0005, 8'h72, BAR_BASE + 32'h14);
        send_packet(3);
        wait_for_error(6);
        cfg_write(6'h01, 32'h0000_0002, 4'h1);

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
        fc_update_cplh  = 4;
        fc_update_cpld  = 4;
        @(negedge clk);
        fc_update_valid = 1'b0;
        fc_update_cplh  = 0;
        fc_update_cpld  = 0;
        make_request(1'b0, 1, 16'h0007, 8'h74, BAR_BASE + 32'h30);
        send_packet(3);
        wait_for_completion();
        check_equal(observed[3], 32'hcafe_f00d, "Legal request after overflow");

        // Test 8: a 16-DW write commits sequentially and returns exact data.
        $display("TEST 8: 16-DW sequential write and read");
        clear_observers();
        update_fc_limits(8'd20, 12'd20);
        make_request(1'b1, 16, 16'h2001, 8'h80, BAR_BASE + 32'h40);
        for (i = 0; i < 16; i = i + 1)
            stimulus[i+3] = 32'h6000_0000 + i;
        send_packet(19);
        make_request(1'b0, 16, 16'h2002, 8'h81, BAR_BASE + 32'h40);
        send_packet(3);
        wait_for_completion();
        check_equal(observed_len, 19, "16-DW completion packet length");
        check_equal(observed[2][31:16], 16'h2002, "16-DW completion requester");
        check_equal(observed[2][15:8], 8'h81, "16-DW completion tag");
        check_equal(observed[2][6:0], 7'h40, "16-DW completion lower address");
        for (i = 0; i < 16; i = i + 1)
            check_equal(observed[i+3], 32'h6000_0000 + i,
                        "16-DW sequential-commit payload");

        // Test 9: a request starting in BAR0 but ending outside is rejected.
        $display("TEST 9: end-address BAR crossing");
        clear_observers();
        make_request(1'b1, 4, 16'h2003, 8'h82, BAR_BASE + 32'hf8);
        for (i = 0; i < 4; i = i + 1)
            stimulus[i+3] = 32'h7000_0000 + i;
        send_packet(7);
        wait_for_error(5);
        repeat (5) @(posedge clk);
        if (completion_seen) begin
            $error("Unexpected completion for end-address BAR crossing");
            errors = errors + 1;
        end

        // Test 10: aligned-address rule is enforced.
        $display("TEST 10: unaligned read address");
        clear_observers();
        make_request(1'b0, 1, 16'h2004, 8'h83, BAR_BASE + 32'h42);
        send_packet(3);
        wait_for_error(3);

        // Test 11: single-DW requests must have Last BE equal to zero.
        $display("TEST 11: invalid single-DW Last BE");
        clear_observers();
        make_request(1'b0, 1, 16'h2005, 8'h84, BAR_BASE + 32'h40);
        stimulus[1][7:4] = 4'hf;
        send_packet(3);
        wait_for_error(7);

        // Test 12: a non-SOP beat in the idle state reports framing error and recovers.
        $display("TEST 12: missing-SOP error and recovery");
        clear_observers();
        @(negedge clk);
        rx_valid = 1'b1;
        rx_sop   = 1'b0;
        rx_eop   = 1'b0;
        rx_data  = 32'hfeed_0000;
        @(posedge clk);
        while (!rx_ready)
            @(posedge clk);
        @(negedge clk);
        rx_valid = 1'b0;
        rx_data  = 0;
        wait_for_error(1);
        clear_observers();
        make_request(1'b1, 1, 16'h2006, 8'h85, BAR_BASE + 32'h34);
        stimulus[3] = 32'h1234_abcd;
        send_packet(4);
        make_request(1'b0, 1, 16'h2006, 8'h85, BAR_BASE + 32'h34);
        send_packet(3);
        wait_for_completion();
        check_equal(observed[3], 32'h1234_abcd, "Legal request after framing error");

        // Test 13: asynchronous reset cancels a stalled completion immediately.
        $display("TEST 13: reset during stalled TX");
        clear_observers();
        make_request(1'b0, 1, 16'h2007, 8'h86, BAR_BASE + 32'h34);
        tx_ready = 1'b0;
        send_packet(3);
        wait (tx_valid);
        @(negedge clk);
        rst_n = 1'b0;
        #1;
        if (tx_valid || rx_ready) begin
            $error("Interfaces remained active during reset");
            errors = errors + 1;
        end
        if (cfg_memory_enable || (cfg_bar0_base != 0)) begin
            $error("Configuration state did not reset");
            errors = errors + 1;
        end
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n   = 1'b1;
        tx_ready = 1'b1;
        cfg_write(6'h04, BAR_BASE, 4'hf);
        cfg_write(6'h01, 32'h0000_0002, 4'h1);
        clear_observers();
        make_request(1'b0, 1, 16'h2008, 8'h87, BAR_BASE + 32'h34);
        send_packet(3);
        wait_for_completion();
        check_equal(observed[3], 32'h1234_abcd, "Read after reset recovery");

        // Test 14: CfgRd0 returns identity/layout registers and exact metadata.
        $display("TEST 14: Type 0 configuration reads and completion metadata");
        update_fc_limits(8'd64, 12'd64);
        cfg_read(16'h3000, 8'he0, 6'h00, 4'hf);
        check_equal(observed_len, 4, "Configuration completion packet length");
        check_equal(observed[0][31:24], 8'h4a, "CfgRd0 returns CplD Fmt/Type");
        check_equal(observed[0][9:0], 1, "Configuration completion Length");
        check_equal(observed[1][31:16], 16'h0000, "Configuration Completer ID");
        check_equal(observed[1][15:13], 3'b000, "Configuration Completion Status");
        check_equal(observed[1][11:0], 4, "Configuration Byte Count");
        check_equal(observed[2][31:16], 16'h3000, "Configuration Requester ID");
        check_equal(observed[2][15:8], 8'he0, "Configuration Tag");
        check_equal(observed[2][6:0], 0, "Configuration Lower Address");
        check_equal(observed[3], 32'he001_f1e0, "Device ID and Vendor ID");
        cfg_read(16'h3001, 8'he1, 6'h02, 4'hf);
        check_equal(observed[3], 32'h0580_0001, "Class Code and Revision ID");
        cfg_read(16'h3002, 8'he2, 6'h03, 4'hf);
        check_equal(observed[3], 32'h0000_0000, "Type 0 Header register");

        // Test 15: all-ones BAR sizing followed by a naturally aligned assignment.
        $display("TEST 15: BAR0 sizing and base-address programming");
        cfg_write(6'h04, 32'hffff_ffff, 4'hf);
        cfg_read(16'h3003, 8'he3, 6'h04, 4'hf);
        check_equal(observed[3], BAR_MASK, "BAR0 all-ones sizing response");
        check_equal(cfg_bar0_base, BAR_MASK, "BAR0 internal sizing state");
        cfg_write(6'h04, BAR_BASE, 4'hf);
        cfg_read(16'h3004, 8'he4, 6'h04, 4'hf);
        check_equal(observed[3], BAR_BASE, "Programmed BAR0 readback");
        check_equal(cfg_bar0_base, BAR_BASE, "Programmed BAR0 output");

        // Test 16: Command byte enables work and read-only IDs ignore writes.
        $display("TEST 16: Command byte enables and read-only registers");
        cfg_write(6'h01, 32'hffff_ffff, 4'hf);
        cfg_read(16'h3005, 8'he5, 6'h01, 4'hf);
        check_equal(observed[3], 32'h0000_0006, "Implemented Command bits only");
        cfg_write(6'h00, 32'hffff_ffff, 4'hf);
        cfg_read(16'h3006, 8'he6, 6'h00, 4'hf);
        check_equal(observed[3], 32'he001_f1e0, "Read-only ID write ignored");
        cfg_write(6'h01, 32'h0000_0000, 4'h1);
        cfg_read(16'h3007, 8'he7, 6'h01, 4'hf);
        check_equal(observed[3], 32'h0000_0000, "Command low-byte write");
        cfg_write(6'h01, 32'h0000_0002, 4'h1);
        cfg_read(16'h3008, 8'he8, 6'h01, 4'hf);
        check_equal(observed[3], 32'h0000_0002, "Memory Space Enable restored");

        // Test 17: a different BDF is not claimed; a legal read then recovers.
        $display("TEST 17: Type 0 BDF routing mismatch");
        clear_observers();
        make_cfg_request(1'b0, 16'h3009, 8'he9, 8'h00, 5'h01, 3'h0,
                         6'h00, 4'hf, 32'b0);
        send_packet(3);
        wait_for_error(4);
        repeat (5) @(posedge clk);
        if (completion_seen) begin
            $error("Unexpected completion for mismatched configuration BDF");
            errors = errors + 1;
        end
        cfg_read(16'h300a, 8'hea, 6'h00, 4'hf);
        check_equal(observed[3], 32'he001_f1e0, "Configuration read after mismatch");

        // Test 18: disabling Memory Space blocks posted writes as well as reads.
        $display("TEST 18: Memory Space Enable protects posted-write data");
        make_request(1'b1, 1, 16'h300b, 8'heb, BAR_BASE + 32'h38);
        stimulus[3] = 32'h0bad_f00d;
        send_packet(4);
        repeat (3) @(posedge clk);
        cfg_write(6'h01, 32'h0000_0000, 4'h1);
        clear_observers();
        make_request(1'b1, 1, 16'h300c, 8'hec, BAR_BASE + 32'h38);
        stimulus[3] = 32'hdead_beef;
        send_packet(4);
        wait_for_error(6);
        cfg_write(6'h01, 32'h0000_0002, 4'h1);
        clear_observers();
        make_request(1'b0, 1, 16'h300d, 8'hed, BAR_BASE + 32'h38);
        send_packet(3);
        wait_for_completion();
        check_equal(observed[3], 32'h0bad_f00d, "Disabled write did not modify memory");

        // Test 19: malformed configuration requests report local errors.
        $display("TEST 19: malformed Configuration Read requests");
        clear_observers();
        make_cfg_request(1'b0, 16'h300e, 8'hee, 8'h00, 5'h00, 3'h0,
                         6'h00, 4'hf, 32'b0);
        stimulus[0][9:0] = 10'd2;
        send_packet(3);
        wait_for_error(3);
        clear_observers();
        make_cfg_request(1'b0, 16'h300f, 8'hef, 8'h00, 5'h00, 3'h0,
                         6'h00, 4'h0, 32'b0);
        send_packet(3);
        wait_for_error(7);
        cfg_read(16'h3010, 8'hf0, 6'h00, 4'hf);
        check_equal(observed[3], 32'he001_f1e0, "Configuration recovery after errors");

        if (errors == 0)
            $display("PASS: all directed tests passed");
        else
            $fatal(1, "FAIL: %0d checks failed", errors);
        $finish;
    end

    initial begin
        #40000;
        $fatal(1, "Global testbench timeout");
    end
endmodule

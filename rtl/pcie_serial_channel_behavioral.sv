// One-direction behavioral serial channel with one-bit registered latency.
// Bit-error injection flips the current sample. Bit-slip injection repeats the
// previous output sample, inserting one bit and shifting subsequent alignment.
module pcie_serial_channel_behavioral (
    input  logic        bit_clk,
    input  logic        rst_n,
    input  logic        tx_bit,
    output logic        rx_bit,
    input  logic        inject_bit_error,
    input  logic        inject_bit_slip,
    output logic [31:0] bit_error_injection_count,
    output logic [31:0] bit_slip_injection_count
);

    always_ff @(posedge bit_clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_bit <= 1'b0;
            bit_error_injection_count <= 0;
            bit_slip_injection_count <= 0;
        end else begin
            if (!inject_bit_slip)
                rx_bit <= tx_bit ^ inject_bit_error;
            if (inject_bit_error)
                bit_error_injection_count <= bit_error_injection_count + 1'b1;
            if (inject_bit_slip)
                bit_slip_injection_count <= bit_slip_injection_count + 1'b1;
        end
    end

endmodule

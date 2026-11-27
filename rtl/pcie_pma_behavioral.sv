// Behavioral Gen1 x1 PMA: 10-bit code groups to LSB-first serial and back.
// The transmitter uses tx_clk for code-group requests and bit_clk for shifting.
// The receiver searches every incoming bit position for either K28.5 encoding.
// This is a simulation/verification model, not an analog CDR or FPGA transceiver.
module pcie_pma_behavioral (
    input  logic        tx_clk,
    input  logic        bit_clk,
    input  logic        rst_n,

    input  logic        tx_code_valid,
    input  logic [9:0]  tx_code,
    output logic        tx_serial,

    input  logic        rx_serial,
    input  logic        realign,
    output logic        rx_code_valid,
    output logic [9:0]  rx_code,
    output logic        rx_locked,
    output logic [3:0]  rx_bit_offset,
    output logic [31:0] rx_lock_count
);

    localparam logic [9:0] COM_RD_NEGATIVE = 10'h17c;
    localparam logic [9:0] COM_RD_POSITIVE = 10'h283;

    logic [9:0] tx_holding_code;
    logic tx_toggle;
    logic tx_seen;
    logic [9:0] tx_shift;
    logic [3:0] tx_bits_left;
    logic tx_active;

    logic [8:0] rx_shift;
    logic [3:0] rx_bit_count;
    logic [9:0] rx_candidate;

    assign tx_serial = tx_active ? tx_shift[0] : 1'b0;
    always_comb rx_candidate = {rx_serial, rx_shift};

    // Capture one code-group request per symbol clock. A toggle conveys the
    // request into the bit-clock process without driving shift registers from
    // two clocks. The simulation clock plan supplies ten bit periods per code.
    always_ff @(posedge tx_clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_holding_code <= 0;
            tx_toggle <= 1'b0;
        end else if (tx_code_valid) begin
            tx_holding_code <= tx_code;
            tx_toggle <= ~tx_toggle;
        end
    end

    // Load a pending code, then emit code[0] first. With the documented clock
    // plan, a new request is observed just after the previous tenth bit.
    always_ff @(negedge bit_clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_seen <= 1'b0;
            tx_shift <= 0;
            tx_bits_left <= 0;
            tx_active <= 1'b0;
        end else if (tx_toggle != tx_seen) begin
            tx_seen <= tx_toggle;
            tx_shift <= tx_holding_code;
            tx_bits_left <= 4'd9;
            tx_active <= 1'b1;
        end else if (tx_active) begin
            if (tx_bits_left == 0) begin
                tx_active <= 1'b0;
            end else begin
                tx_shift <= {1'b0, tx_shift[9:1]};
                tx_bits_left <= tx_bits_left - 1'b1;
            end
        end
    end

    // Sliding COM search while unlocked. After a match, complete groups are
    // presented for an entire symbol period so the slower PCS samples each one.
    // External realign is requested after PCS code/disparity errors or an
    // explicit serial-link retrain. Repeated TS1 COM symbols permit relock.
    always_ff @(posedge bit_clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_shift <= 0;
            rx_bit_count <= 0;
            rx_code <= 0;
            rx_code_valid <= 1'b0;
            rx_locked <= 1'b0;
            rx_bit_offset <= 0;
            rx_lock_count <= 0;
        end else if (realign) begin
            rx_bit_count <= 0;
            rx_code_valid <= 1'b0;
            rx_locked <= 1'b0;
            rx_bit_offset <= 0;
        end else begin
            rx_shift <= {rx_serial, rx_shift[8:1]};
            if (!rx_locked) begin
                rx_code_valid <= 1'b0;
                rx_bit_offset <= (rx_bit_offset == 4'd9) ?
                                 4'd0 : rx_bit_offset + 1'b1;
                if ((rx_candidate == COM_RD_NEGATIVE) ||
                    (rx_candidate == COM_RD_POSITIVE)) begin
                    rx_locked <= 1'b1;
                    rx_code_valid <= 1'b1;
                    rx_code <= rx_candidate;
                    rx_bit_count <= 0;
                    rx_bit_offset <= 0;
                    rx_lock_count <= rx_lock_count + 1'b1;
                end
            end else begin
                if (rx_bit_count == 4'd9) begin
                    rx_code <= rx_candidate;
                    rx_code_valid <= 1'b1;
                    rx_bit_count <= 0;
                end else begin
                    rx_bit_count <= rx_bit_count + 1'b1;
                end
            end
        end
    end

endmodule

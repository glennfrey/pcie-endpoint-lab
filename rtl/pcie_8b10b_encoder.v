module pcie_8b10b_encoder (
    input        clk,
    input        reset,       // Synchronous active-high reset
    input        enable,
    input  [7:0] data_in,
    input        k_in,
    output [9:0] code_out,    // code_out[0]=a, code_out[5]=i, code_out[9]=j
    output reg   rd_out,      // 0=negative running disparity, 1=positive
    output reg   invalid_k
);

    wire [4:0] x = data_in[4:0];
    wire [2:0] y = data_in[7:5];

    reg [5:0] code6;          // Displayed as abcdei
    reg [3:0] code4;          // Displayed as fghj
    reg       flip6;
    reg       rd_mid;
    reg       use_alt7;

    reg [3:0] ones;
    integer bit_index;

    always @(*) begin
        code6    = 6'b0;
        code4    = 4'b0;
        flip6    = 1'b0;
        rd_mid   = rd_out;
        use_alt7 = 1'b0;
        invalid_k = k_in && !((x == 5'd28) ||
                              ((y == 3'd7) &&
                               ((x == 5'd23) || (x == 5'd27) ||
                                (x == 5'd29) || (x == 5'd30))));

        if (!invalid_k) begin
            if (k_in && (x == 5'd28)) begin
                code6 = rd_out ? 6'b110000 : 6'b001111;
                case (y)
                    3'd0: code4 = rd_out ? 4'b1011 : 4'b0100;
                    3'd1: code4 = rd_out ? 4'b0110 : 4'b1001;
                    3'd2: code4 = rd_out ? 4'b1010 : 4'b0101;
                    3'd3: code4 = rd_out ? 4'b1100 : 4'b0011;
                    3'd4: code4 = rd_out ? 4'b1101 : 4'b0010;
                    3'd5: code4 = rd_out ? 4'b0101 : 4'b1010;
                    3'd6: code4 = rd_out ? 4'b1001 : 4'b0110;
                    3'd7: code4 = rd_out ? 4'b0111 : 4'b1000;
                endcase
            end
            else begin
                case (x)
                    5'd0: code6 = rd_out ? 6'b011000 : 6'b100111;
                    5'd1: code6 = rd_out ? 6'b100010 : 6'b011101;
                    5'd2: code6 = rd_out ? 6'b010010 : 6'b101101;
                    5'd3: code6 = 6'b110001;
                    5'd4: code6 = rd_out ? 6'b001010 : 6'b110101;
                    5'd5: code6 = 6'b101001;
                    5'd6: code6 = 6'b011001;
                    5'd7: code6 = rd_out ? 6'b000111 : 6'b111000;
                    5'd8: code6 = rd_out ? 6'b000110 : 6'b111001;
                    5'd9: code6 = 6'b100101;
                    5'd10: code6 = 6'b010101;
                    5'd11: code6 = 6'b110100;
                    5'd12: code6 = 6'b001101;
                    5'd13: code6 = 6'b101100;
                    5'd14: code6 = 6'b011100;
                    5'd15: code6 = rd_out ? 6'b101000 : 6'b010111;
                    5'd16: code6 = rd_out ? 6'b100100 : 6'b011011;
                    5'd17: code6 = 6'b100011;
                    5'd18: code6 = 6'b010011;
                    5'd19: code6 = 6'b110010;
                    5'd20: code6 = 6'b001011;
                    5'd21: code6 = 6'b101010;
                    5'd22: code6 = 6'b011010;
                    5'd23: code6 = rd_out ? 6'b000101 : 6'b111010;
                    5'd24: code6 = rd_out ? 6'b001100 : 6'b110011;
                    5'd25: code6 = 6'b100110;
                    5'd26: code6 = 6'b010110;
                    5'd27: code6 = rd_out ? 6'b001001 : 6'b110110;
                    5'd28: code6 = 6'b001110;
                    5'd29: code6 = rd_out ? 6'b010001 : 6'b101110;
                    5'd30: code6 = rd_out ? 6'b100001 : 6'b011110;
                    5'd31: code6 = rd_out ? 6'b010100 : 6'b101011;
                endcase

                case (x)
                    5'd0: flip6 = 1'b1;
                    5'd1: flip6 = 1'b1;
                    5'd2: flip6 = 1'b1;
                    5'd4: flip6 = 1'b1;
                    5'd8: flip6 = 1'b1;
                    5'd15: flip6 = 1'b1;
                    5'd16: flip6 = 1'b1;
                    5'd23: flip6 = 1'b1;
                    5'd24: flip6 = 1'b1;
                    5'd27: flip6 = 1'b1;
                    5'd29: flip6 = 1'b1;
                    5'd30: flip6 = 1'b1;
                    5'd31: flip6 = 1'b1;
                    default: flip6 = 1'b0;
                endcase

                rd_mid = rd_out ^ flip6;

                // Alternate D.x.7 encodings prevent excessive run length.
                use_alt7 = !k_in && (y == 3'd7) &&
                           ((!rd_out && ((x == 5'd17) || (x == 5'd18) ||
                                         (x == 5'd20))) ||
                            ( rd_out && ((x == 5'd11) || (x == 5'd13) ||
                                         (x == 5'd14))));

                if (k_in || use_alt7)
                    code4 = rd_mid ? 4'b1000 : 4'b0111;
                else begin
                    case (y)
                        3'd0: code4 = rd_mid ? 4'b0100 : 4'b1011;
                        3'd1: code4 = 4'b1001;
                        3'd2: code4 = 4'b0101;
                        3'd3: code4 = rd_mid ? 4'b0011 : 4'b1100;
                        3'd4: code4 = rd_mid ? 4'b0010 : 4'b1101;
                        3'd5: code4 = 4'b1010;
                        3'd6: code4 = 4'b0110;
                        3'd7: code4 = rd_mid ? 4'b0001 : 4'b1110;
                    endcase
                end
            end
        end
    end

    // Reverse the displayed abcdeifghj order into transmission bit positions.
    assign code_out = invalid_k ? 10'b0 :
                      {code4[0], code4[1], code4[2], code4[3],
                       code6[0], code6[1], code6[2], code6[3],
                       code6[4], code6[5]};

    always @(*) begin
        ones = 4'd0;
        for (bit_index = 0; bit_index < 10; bit_index = bit_index + 1)
            ones = ones + {3'b000, code_out[bit_index]};
    end

    always @(posedge clk) begin
        if (reset)
            rd_out <= 1'b0;
        else if (enable && !invalid_k) begin
            if (ones > 4'd5)
                rd_out <= 1'b1;
            else if (ones < 4'd5)
                rd_out <= 1'b0;
        end
    end

endmodule

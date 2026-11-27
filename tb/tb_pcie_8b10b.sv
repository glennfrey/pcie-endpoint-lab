`timescale 1ns/1ps

module tb_pcie_8b10b;

    reg        clk;
    reg        reset;
    reg        enable;
    reg  [7:0] data_in;
    reg        k_in;

    reg        use_injected_code;
    reg  [9:0] injected_code;

    wire [9:0] tx_code;
    wire [9:0] rx_code;
    wire       invalid_k;
    wire       rd_encoder;

    wire [7:0] decoded_data;
    wire       decoded_k;
    wire       code_invalid;
    wire       disparity_error;
    wire       rd_decoder;

    integer i;
    integer rd_wanted;
    integer tested_symbols;
    reg     saved_rd;
    reg [9:0] last_tx_code;

    assign rx_code = use_injected_code ? injected_code : tx_code;

    pcie_8b10b_encoder encoder (
        .clk       (clk),
        .reset     (reset),
        .enable    (enable),
        .data_in   (data_in),
        .k_in      (k_in),
        .code_out  (tx_code),
        .rd_out    (rd_encoder),
        .invalid_k (invalid_k)
    );

    pcie_8b10b_decoder decoder (
        .clk             (clk),
        .reset           (reset),
        .enable          (enable),
        .rx_code         (rx_code),
        .data_out        (decoded_data),
        .k_out           (decoded_k),
        .code_invalid    (code_invalid),
        .disparity_error (disparity_error),
        .rd_out          (rd_decoder)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    function [7:0] control_value;
        input integer index;
        begin
            case (index)
                0: control_value = 8'h1c; // K28.0
                1: control_value = 8'h3c; // K28.1
                2: control_value = 8'h5c; // K28.2
                3: control_value = 8'h7c; // K28.3
                4: control_value = 8'h9c; // K28.4
                5: control_value = 8'hbc; // K28.5
                6: control_value = 8'hdc; // K28.6
                7: control_value = 8'hfc; // K28.7
                8: control_value = 8'hf7; // K23.7
                9: control_value = 8'hfb; // K27.7
               10: control_value = 8'hfd; // K29.7
               11: control_value = 8'hfe; // K30.7
                default: control_value = 8'h00;
            endcase
        end
    endfunction


    // Golden reference for the exact transmitted code in each initial RD state.
    function [9:0] reference_code;
        input [7:0] reference_data;
        input       reference_k;
        input       reference_rd;
        begin
            case ({reference_k, reference_rd, reference_data})
                10'b00_00000000: reference_code = 10'h0b9;
                10'b00_00000001: reference_code = 10'h0ae;
                10'b00_00000010: reference_code = 10'h0ad;
                10'b00_00000011: reference_code = 10'h363;
                10'b00_00000100: reference_code = 10'h0ab;
                10'b00_00000101: reference_code = 10'h365;
                10'b00_00000110: reference_code = 10'h366;
                10'b00_00000111: reference_code = 10'h347;
                10'b00_00001000: reference_code = 10'h0a7;
                10'b00_00001001: reference_code = 10'h369;
                10'b00_00001010: reference_code = 10'h36a;
                10'b00_00001011: reference_code = 10'h34b;
                10'b00_00001100: reference_code = 10'h36c;
                10'b00_00001101: reference_code = 10'h34d;
                10'b00_00001110: reference_code = 10'h34e;
                10'b00_00001111: reference_code = 10'h0ba;
                10'b00_00010000: reference_code = 10'h0b6;
                10'b00_00010001: reference_code = 10'h371;
                10'b00_00010010: reference_code = 10'h372;
                10'b00_00010011: reference_code = 10'h353;
                10'b00_00010100: reference_code = 10'h374;
                10'b00_00010101: reference_code = 10'h355;
                10'b00_00010110: reference_code = 10'h356;
                10'b00_00010111: reference_code = 10'h097;
                10'b00_00011000: reference_code = 10'h0b3;
                10'b00_00011001: reference_code = 10'h359;
                10'b00_00011010: reference_code = 10'h35a;
                10'b00_00011011: reference_code = 10'h09b;
                10'b00_00011100: reference_code = 10'h35c;
                10'b00_00011101: reference_code = 10'h09d;
                10'b00_00011110: reference_code = 10'h09e;
                10'b00_00011111: reference_code = 10'h0b5;
                10'b00_00100000: reference_code = 10'h279;
                10'b00_00100001: reference_code = 10'h26e;
                10'b00_00100010: reference_code = 10'h26d;
                10'b00_00100011: reference_code = 10'h263;
                10'b00_00100100: reference_code = 10'h26b;
                10'b00_00100101: reference_code = 10'h265;
                10'b00_00100110: reference_code = 10'h266;
                10'b00_00100111: reference_code = 10'h247;
                10'b00_00101000: reference_code = 10'h267;
                10'b00_00101001: reference_code = 10'h269;
                10'b00_00101010: reference_code = 10'h26a;
                10'b00_00101011: reference_code = 10'h24b;
                10'b00_00101100: reference_code = 10'h26c;
                10'b00_00101101: reference_code = 10'h24d;
                10'b00_00101110: reference_code = 10'h24e;
                10'b00_00101111: reference_code = 10'h27a;
                10'b00_00110000: reference_code = 10'h276;
                10'b00_00110001: reference_code = 10'h271;
                10'b00_00110010: reference_code = 10'h272;
                10'b00_00110011: reference_code = 10'h253;
                10'b00_00110100: reference_code = 10'h274;
                10'b00_00110101: reference_code = 10'h255;
                10'b00_00110110: reference_code = 10'h256;
                10'b00_00110111: reference_code = 10'h257;
                10'b00_00111000: reference_code = 10'h273;
                10'b00_00111001: reference_code = 10'h259;
                10'b00_00111010: reference_code = 10'h25a;
                10'b00_00111011: reference_code = 10'h25b;
                10'b00_00111100: reference_code = 10'h25c;
                10'b00_00111101: reference_code = 10'h25d;
                10'b00_00111110: reference_code = 10'h25e;
                10'b00_00111111: reference_code = 10'h275;
                10'b00_01000000: reference_code = 10'h2b9;
                10'b00_01000001: reference_code = 10'h2ae;
                10'b00_01000010: reference_code = 10'h2ad;
                10'b00_01000011: reference_code = 10'h2a3;
                10'b00_01000100: reference_code = 10'h2ab;
                10'b00_01000101: reference_code = 10'h2a5;
                10'b00_01000110: reference_code = 10'h2a6;
                10'b00_01000111: reference_code = 10'h287;
                10'b00_01001000: reference_code = 10'h2a7;
                10'b00_01001001: reference_code = 10'h2a9;
                10'b00_01001010: reference_code = 10'h2aa;
                10'b00_01001011: reference_code = 10'h28b;
                10'b00_01001100: reference_code = 10'h2ac;
                10'b00_01001101: reference_code = 10'h28d;
                10'b00_01001110: reference_code = 10'h28e;
                10'b00_01001111: reference_code = 10'h2ba;
                10'b00_01010000: reference_code = 10'h2b6;
                10'b00_01010001: reference_code = 10'h2b1;
                10'b00_01010010: reference_code = 10'h2b2;
                10'b00_01010011: reference_code = 10'h293;
                10'b00_01010100: reference_code = 10'h2b4;
                10'b00_01010101: reference_code = 10'h295;
                10'b00_01010110: reference_code = 10'h296;
                10'b00_01010111: reference_code = 10'h297;
                10'b00_01011000: reference_code = 10'h2b3;
                10'b00_01011001: reference_code = 10'h299;
                10'b00_01011010: reference_code = 10'h29a;
                10'b00_01011011: reference_code = 10'h29b;
                10'b00_01011100: reference_code = 10'h29c;
                10'b00_01011101: reference_code = 10'h29d;
                10'b00_01011110: reference_code = 10'h29e;
                10'b00_01011111: reference_code = 10'h2b5;
                10'b00_01100000: reference_code = 10'h339;
                10'b00_01100001: reference_code = 10'h32e;
                10'b00_01100010: reference_code = 10'h32d;
                10'b00_01100011: reference_code = 10'h0e3;
                10'b00_01100100: reference_code = 10'h32b;
                10'b00_01100101: reference_code = 10'h0e5;
                10'b00_01100110: reference_code = 10'h0e6;
                10'b00_01100111: reference_code = 10'h0c7;
                10'b00_01101000: reference_code = 10'h327;
                10'b00_01101001: reference_code = 10'h0e9;
                10'b00_01101010: reference_code = 10'h0ea;
                10'b00_01101011: reference_code = 10'h0cb;
                10'b00_01101100: reference_code = 10'h0ec;
                10'b00_01101101: reference_code = 10'h0cd;
                10'b00_01101110: reference_code = 10'h0ce;
                10'b00_01101111: reference_code = 10'h33a;
                10'b00_01110000: reference_code = 10'h336;
                10'b00_01110001: reference_code = 10'h0f1;
                10'b00_01110010: reference_code = 10'h0f2;
                10'b00_01110011: reference_code = 10'h0d3;
                10'b00_01110100: reference_code = 10'h0f4;
                10'b00_01110101: reference_code = 10'h0d5;
                10'b00_01110110: reference_code = 10'h0d6;
                10'b00_01110111: reference_code = 10'h317;
                10'b00_01111000: reference_code = 10'h333;
                10'b00_01111001: reference_code = 10'h0d9;
                10'b00_01111010: reference_code = 10'h0da;
                10'b00_01111011: reference_code = 10'h31b;
                10'b00_01111100: reference_code = 10'h0dc;
                10'b00_01111101: reference_code = 10'h31d;
                10'b00_01111110: reference_code = 10'h31e;
                10'b00_01111111: reference_code = 10'h335;
                10'b00_10000000: reference_code = 10'h139;
                10'b00_10000001: reference_code = 10'h12e;
                10'b00_10000010: reference_code = 10'h12d;
                10'b00_10000011: reference_code = 10'h2e3;
                10'b00_10000100: reference_code = 10'h12b;
                10'b00_10000101: reference_code = 10'h2e5;
                10'b00_10000110: reference_code = 10'h2e6;
                10'b00_10000111: reference_code = 10'h2c7;
                10'b00_10001000: reference_code = 10'h127;
                10'b00_10001001: reference_code = 10'h2e9;
                10'b00_10001010: reference_code = 10'h2ea;
                10'b00_10001011: reference_code = 10'h2cb;
                10'b00_10001100: reference_code = 10'h2ec;
                10'b00_10001101: reference_code = 10'h2cd;
                10'b00_10001110: reference_code = 10'h2ce;
                10'b00_10001111: reference_code = 10'h13a;
                10'b00_10010000: reference_code = 10'h136;
                10'b00_10010001: reference_code = 10'h2f1;
                10'b00_10010010: reference_code = 10'h2f2;
                10'b00_10010011: reference_code = 10'h2d3;
                10'b00_10010100: reference_code = 10'h2f4;
                10'b00_10010101: reference_code = 10'h2d5;
                10'b00_10010110: reference_code = 10'h2d6;
                10'b00_10010111: reference_code = 10'h117;
                10'b00_10011000: reference_code = 10'h133;
                10'b00_10011001: reference_code = 10'h2d9;
                10'b00_10011010: reference_code = 10'h2da;
                10'b00_10011011: reference_code = 10'h11b;
                10'b00_10011100: reference_code = 10'h2dc;
                10'b00_10011101: reference_code = 10'h11d;
                10'b00_10011110: reference_code = 10'h11e;
                10'b00_10011111: reference_code = 10'h135;
                10'b00_10100000: reference_code = 10'h179;
                10'b00_10100001: reference_code = 10'h16e;
                10'b00_10100010: reference_code = 10'h16d;
                10'b00_10100011: reference_code = 10'h163;
                10'b00_10100100: reference_code = 10'h16b;
                10'b00_10100101: reference_code = 10'h165;
                10'b00_10100110: reference_code = 10'h166;
                10'b00_10100111: reference_code = 10'h147;
                10'b00_10101000: reference_code = 10'h167;
                10'b00_10101001: reference_code = 10'h169;
                10'b00_10101010: reference_code = 10'h16a;
                10'b00_10101011: reference_code = 10'h14b;
                10'b00_10101100: reference_code = 10'h16c;
                10'b00_10101101: reference_code = 10'h14d;
                10'b00_10101110: reference_code = 10'h14e;
                10'b00_10101111: reference_code = 10'h17a;
                10'b00_10110000: reference_code = 10'h176;
                10'b00_10110001: reference_code = 10'h171;
                10'b00_10110010: reference_code = 10'h172;
                10'b00_10110011: reference_code = 10'h153;
                10'b00_10110100: reference_code = 10'h174;
                10'b00_10110101: reference_code = 10'h155;
                10'b00_10110110: reference_code = 10'h156;
                10'b00_10110111: reference_code = 10'h157;
                10'b00_10111000: reference_code = 10'h173;
                10'b00_10111001: reference_code = 10'h159;
                10'b00_10111010: reference_code = 10'h15a;
                10'b00_10111011: reference_code = 10'h15b;
                10'b00_10111100: reference_code = 10'h15c;
                10'b00_10111101: reference_code = 10'h15d;
                10'b00_10111110: reference_code = 10'h15e;
                10'b00_10111111: reference_code = 10'h175;
                10'b00_11000000: reference_code = 10'h1b9;
                10'b00_11000001: reference_code = 10'h1ae;
                10'b00_11000010: reference_code = 10'h1ad;
                10'b00_11000011: reference_code = 10'h1a3;
                10'b00_11000100: reference_code = 10'h1ab;
                10'b00_11000101: reference_code = 10'h1a5;
                10'b00_11000110: reference_code = 10'h1a6;
                10'b00_11000111: reference_code = 10'h187;
                10'b00_11001000: reference_code = 10'h1a7;
                10'b00_11001001: reference_code = 10'h1a9;
                10'b00_11001010: reference_code = 10'h1aa;
                10'b00_11001011: reference_code = 10'h18b;
                10'b00_11001100: reference_code = 10'h1ac;
                10'b00_11001101: reference_code = 10'h18d;
                10'b00_11001110: reference_code = 10'h18e;
                10'b00_11001111: reference_code = 10'h1ba;
                10'b00_11010000: reference_code = 10'h1b6;
                10'b00_11010001: reference_code = 10'h1b1;
                10'b00_11010010: reference_code = 10'h1b2;
                10'b00_11010011: reference_code = 10'h193;
                10'b00_11010100: reference_code = 10'h1b4;
                10'b00_11010101: reference_code = 10'h195;
                10'b00_11010110: reference_code = 10'h196;
                10'b00_11010111: reference_code = 10'h197;
                10'b00_11011000: reference_code = 10'h1b3;
                10'b00_11011001: reference_code = 10'h199;
                10'b00_11011010: reference_code = 10'h19a;
                10'b00_11011011: reference_code = 10'h19b;
                10'b00_11011100: reference_code = 10'h19c;
                10'b00_11011101: reference_code = 10'h19d;
                10'b00_11011110: reference_code = 10'h19e;
                10'b00_11011111: reference_code = 10'h1b5;
                10'b00_11100000: reference_code = 10'h239;
                10'b00_11100001: reference_code = 10'h22e;
                10'b00_11100010: reference_code = 10'h22d;
                10'b00_11100011: reference_code = 10'h1e3;
                10'b00_11100100: reference_code = 10'h22b;
                10'b00_11100101: reference_code = 10'h1e5;
                10'b00_11100110: reference_code = 10'h1e6;
                10'b00_11100111: reference_code = 10'h1c7;
                10'b00_11101000: reference_code = 10'h227;
                10'b00_11101001: reference_code = 10'h1e9;
                10'b00_11101010: reference_code = 10'h1ea;
                10'b00_11101011: reference_code = 10'h1cb;
                10'b00_11101100: reference_code = 10'h1ec;
                10'b00_11101101: reference_code = 10'h1cd;
                10'b00_11101110: reference_code = 10'h1ce;
                10'b00_11101111: reference_code = 10'h23a;
                10'b00_11110000: reference_code = 10'h236;
                10'b00_11110001: reference_code = 10'h3b1;
                10'b00_11110010: reference_code = 10'h3b2;
                10'b00_11110011: reference_code = 10'h1d3;
                10'b00_11110100: reference_code = 10'h3b4;
                10'b00_11110101: reference_code = 10'h1d5;
                10'b00_11110110: reference_code = 10'h1d6;
                10'b00_11110111: reference_code = 10'h217;
                10'b00_11111000: reference_code = 10'h233;
                10'b00_11111001: reference_code = 10'h1d9;
                10'b00_11111010: reference_code = 10'h1da;
                10'b00_11111011: reference_code = 10'h21b;
                10'b00_11111100: reference_code = 10'h1dc;
                10'b00_11111101: reference_code = 10'h21d;
                10'b00_11111110: reference_code = 10'h21e;
                10'b00_11111111: reference_code = 10'h235;
                10'b01_00000000: reference_code = 10'h346;
                10'b01_00000001: reference_code = 10'h351;
                10'b01_00000010: reference_code = 10'h352;
                10'b01_00000011: reference_code = 10'h0a3;
                10'b01_00000100: reference_code = 10'h354;
                10'b01_00000101: reference_code = 10'h0a5;
                10'b01_00000110: reference_code = 10'h0a6;
                10'b01_00000111: reference_code = 10'h0b8;
                10'b01_00001000: reference_code = 10'h358;
                10'b01_00001001: reference_code = 10'h0a9;
                10'b01_00001010: reference_code = 10'h0aa;
                10'b01_00001011: reference_code = 10'h08b;
                10'b01_00001100: reference_code = 10'h0ac;
                10'b01_00001101: reference_code = 10'h08d;
                10'b01_00001110: reference_code = 10'h08e;
                10'b01_00001111: reference_code = 10'h345;
                10'b01_00010000: reference_code = 10'h349;
                10'b01_00010001: reference_code = 10'h0b1;
                10'b01_00010010: reference_code = 10'h0b2;
                10'b01_00010011: reference_code = 10'h093;
                10'b01_00010100: reference_code = 10'h0b4;
                10'b01_00010101: reference_code = 10'h095;
                10'b01_00010110: reference_code = 10'h096;
                10'b01_00010111: reference_code = 10'h368;
                10'b01_00011000: reference_code = 10'h34c;
                10'b01_00011001: reference_code = 10'h099;
                10'b01_00011010: reference_code = 10'h09a;
                10'b01_00011011: reference_code = 10'h364;
                10'b01_00011100: reference_code = 10'h09c;
                10'b01_00011101: reference_code = 10'h362;
                10'b01_00011110: reference_code = 10'h361;
                10'b01_00011111: reference_code = 10'h34a;
                10'b01_00100000: reference_code = 10'h246;
                10'b01_00100001: reference_code = 10'h251;
                10'b01_00100010: reference_code = 10'h252;
                10'b01_00100011: reference_code = 10'h263;
                10'b01_00100100: reference_code = 10'h254;
                10'b01_00100101: reference_code = 10'h265;
                10'b01_00100110: reference_code = 10'h266;
                10'b01_00100111: reference_code = 10'h278;
                10'b01_00101000: reference_code = 10'h258;
                10'b01_00101001: reference_code = 10'h269;
                10'b01_00101010: reference_code = 10'h26a;
                10'b01_00101011: reference_code = 10'h24b;
                10'b01_00101100: reference_code = 10'h26c;
                10'b01_00101101: reference_code = 10'h24d;
                10'b01_00101110: reference_code = 10'h24e;
                10'b01_00101111: reference_code = 10'h245;
                10'b01_00110000: reference_code = 10'h249;
                10'b01_00110001: reference_code = 10'h271;
                10'b01_00110010: reference_code = 10'h272;
                10'b01_00110011: reference_code = 10'h253;
                10'b01_00110100: reference_code = 10'h274;
                10'b01_00110101: reference_code = 10'h255;
                10'b01_00110110: reference_code = 10'h256;
                10'b01_00110111: reference_code = 10'h268;
                10'b01_00111000: reference_code = 10'h24c;
                10'b01_00111001: reference_code = 10'h259;
                10'b01_00111010: reference_code = 10'h25a;
                10'b01_00111011: reference_code = 10'h264;
                10'b01_00111100: reference_code = 10'h25c;
                10'b01_00111101: reference_code = 10'h262;
                10'b01_00111110: reference_code = 10'h261;
                10'b01_00111111: reference_code = 10'h24a;
                10'b01_01000000: reference_code = 10'h286;
                10'b01_01000001: reference_code = 10'h291;
                10'b01_01000010: reference_code = 10'h292;
                10'b01_01000011: reference_code = 10'h2a3;
                10'b01_01000100: reference_code = 10'h294;
                10'b01_01000101: reference_code = 10'h2a5;
                10'b01_01000110: reference_code = 10'h2a6;
                10'b01_01000111: reference_code = 10'h2b8;
                10'b01_01001000: reference_code = 10'h298;
                10'b01_01001001: reference_code = 10'h2a9;
                10'b01_01001010: reference_code = 10'h2aa;
                10'b01_01001011: reference_code = 10'h28b;
                10'b01_01001100: reference_code = 10'h2ac;
                10'b01_01001101: reference_code = 10'h28d;
                10'b01_01001110: reference_code = 10'h28e;
                10'b01_01001111: reference_code = 10'h285;
                10'b01_01010000: reference_code = 10'h289;
                10'b01_01010001: reference_code = 10'h2b1;
                10'b01_01010010: reference_code = 10'h2b2;
                10'b01_01010011: reference_code = 10'h293;
                10'b01_01010100: reference_code = 10'h2b4;
                10'b01_01010101: reference_code = 10'h295;
                10'b01_01010110: reference_code = 10'h296;
                10'b01_01010111: reference_code = 10'h2a8;
                10'b01_01011000: reference_code = 10'h28c;
                10'b01_01011001: reference_code = 10'h299;
                10'b01_01011010: reference_code = 10'h29a;
                10'b01_01011011: reference_code = 10'h2a4;
                10'b01_01011100: reference_code = 10'h29c;
                10'b01_01011101: reference_code = 10'h2a2;
                10'b01_01011110: reference_code = 10'h2a1;
                10'b01_01011111: reference_code = 10'h28a;
                10'b01_01100000: reference_code = 10'h0c6;
                10'b01_01100001: reference_code = 10'h0d1;
                10'b01_01100010: reference_code = 10'h0d2;
                10'b01_01100011: reference_code = 10'h323;
                10'b01_01100100: reference_code = 10'h0d4;
                10'b01_01100101: reference_code = 10'h325;
                10'b01_01100110: reference_code = 10'h326;
                10'b01_01100111: reference_code = 10'h338;
                10'b01_01101000: reference_code = 10'h0d8;
                10'b01_01101001: reference_code = 10'h329;
                10'b01_01101010: reference_code = 10'h32a;
                10'b01_01101011: reference_code = 10'h30b;
                10'b01_01101100: reference_code = 10'h32c;
                10'b01_01101101: reference_code = 10'h30d;
                10'b01_01101110: reference_code = 10'h30e;
                10'b01_01101111: reference_code = 10'h0c5;
                10'b01_01110000: reference_code = 10'h0c9;
                10'b01_01110001: reference_code = 10'h331;
                10'b01_01110010: reference_code = 10'h332;
                10'b01_01110011: reference_code = 10'h313;
                10'b01_01110100: reference_code = 10'h334;
                10'b01_01110101: reference_code = 10'h315;
                10'b01_01110110: reference_code = 10'h316;
                10'b01_01110111: reference_code = 10'h0e8;
                10'b01_01111000: reference_code = 10'h0cc;
                10'b01_01111001: reference_code = 10'h319;
                10'b01_01111010: reference_code = 10'h31a;
                10'b01_01111011: reference_code = 10'h0e4;
                10'b01_01111100: reference_code = 10'h31c;
                10'b01_01111101: reference_code = 10'h0e2;
                10'b01_01111110: reference_code = 10'h0e1;
                10'b01_01111111: reference_code = 10'h0ca;
                10'b01_10000000: reference_code = 10'h2c6;
                10'b01_10000001: reference_code = 10'h2d1;
                10'b01_10000010: reference_code = 10'h2d2;
                10'b01_10000011: reference_code = 10'h123;
                10'b01_10000100: reference_code = 10'h2d4;
                10'b01_10000101: reference_code = 10'h125;
                10'b01_10000110: reference_code = 10'h126;
                10'b01_10000111: reference_code = 10'h138;
                10'b01_10001000: reference_code = 10'h2d8;
                10'b01_10001001: reference_code = 10'h129;
                10'b01_10001010: reference_code = 10'h12a;
                10'b01_10001011: reference_code = 10'h10b;
                10'b01_10001100: reference_code = 10'h12c;
                10'b01_10001101: reference_code = 10'h10d;
                10'b01_10001110: reference_code = 10'h10e;
                10'b01_10001111: reference_code = 10'h2c5;
                10'b01_10010000: reference_code = 10'h2c9;
                10'b01_10010001: reference_code = 10'h131;
                10'b01_10010010: reference_code = 10'h132;
                10'b01_10010011: reference_code = 10'h113;
                10'b01_10010100: reference_code = 10'h134;
                10'b01_10010101: reference_code = 10'h115;
                10'b01_10010110: reference_code = 10'h116;
                10'b01_10010111: reference_code = 10'h2e8;
                10'b01_10011000: reference_code = 10'h2cc;
                10'b01_10011001: reference_code = 10'h119;
                10'b01_10011010: reference_code = 10'h11a;
                10'b01_10011011: reference_code = 10'h2e4;
                10'b01_10011100: reference_code = 10'h11c;
                10'b01_10011101: reference_code = 10'h2e2;
                10'b01_10011110: reference_code = 10'h2e1;
                10'b01_10011111: reference_code = 10'h2ca;
                10'b01_10100000: reference_code = 10'h146;
                10'b01_10100001: reference_code = 10'h151;
                10'b01_10100010: reference_code = 10'h152;
                10'b01_10100011: reference_code = 10'h163;
                10'b01_10100100: reference_code = 10'h154;
                10'b01_10100101: reference_code = 10'h165;
                10'b01_10100110: reference_code = 10'h166;
                10'b01_10100111: reference_code = 10'h178;
                10'b01_10101000: reference_code = 10'h158;
                10'b01_10101001: reference_code = 10'h169;
                10'b01_10101010: reference_code = 10'h16a;
                10'b01_10101011: reference_code = 10'h14b;
                10'b01_10101100: reference_code = 10'h16c;
                10'b01_10101101: reference_code = 10'h14d;
                10'b01_10101110: reference_code = 10'h14e;
                10'b01_10101111: reference_code = 10'h145;
                10'b01_10110000: reference_code = 10'h149;
                10'b01_10110001: reference_code = 10'h171;
                10'b01_10110010: reference_code = 10'h172;
                10'b01_10110011: reference_code = 10'h153;
                10'b01_10110100: reference_code = 10'h174;
                10'b01_10110101: reference_code = 10'h155;
                10'b01_10110110: reference_code = 10'h156;
                10'b01_10110111: reference_code = 10'h168;
                10'b01_10111000: reference_code = 10'h14c;
                10'b01_10111001: reference_code = 10'h159;
                10'b01_10111010: reference_code = 10'h15a;
                10'b01_10111011: reference_code = 10'h164;
                10'b01_10111100: reference_code = 10'h15c;
                10'b01_10111101: reference_code = 10'h162;
                10'b01_10111110: reference_code = 10'h161;
                10'b01_10111111: reference_code = 10'h14a;
                10'b01_11000000: reference_code = 10'h186;
                10'b01_11000001: reference_code = 10'h191;
                10'b01_11000010: reference_code = 10'h192;
                10'b01_11000011: reference_code = 10'h1a3;
                10'b01_11000100: reference_code = 10'h194;
                10'b01_11000101: reference_code = 10'h1a5;
                10'b01_11000110: reference_code = 10'h1a6;
                10'b01_11000111: reference_code = 10'h1b8;
                10'b01_11001000: reference_code = 10'h198;
                10'b01_11001001: reference_code = 10'h1a9;
                10'b01_11001010: reference_code = 10'h1aa;
                10'b01_11001011: reference_code = 10'h18b;
                10'b01_11001100: reference_code = 10'h1ac;
                10'b01_11001101: reference_code = 10'h18d;
                10'b01_11001110: reference_code = 10'h18e;
                10'b01_11001111: reference_code = 10'h185;
                10'b01_11010000: reference_code = 10'h189;
                10'b01_11010001: reference_code = 10'h1b1;
                10'b01_11010010: reference_code = 10'h1b2;
                10'b01_11010011: reference_code = 10'h193;
                10'b01_11010100: reference_code = 10'h1b4;
                10'b01_11010101: reference_code = 10'h195;
                10'b01_11010110: reference_code = 10'h196;
                10'b01_11010111: reference_code = 10'h1a8;
                10'b01_11011000: reference_code = 10'h18c;
                10'b01_11011001: reference_code = 10'h199;
                10'b01_11011010: reference_code = 10'h19a;
                10'b01_11011011: reference_code = 10'h1a4;
                10'b01_11011100: reference_code = 10'h19c;
                10'b01_11011101: reference_code = 10'h1a2;
                10'b01_11011110: reference_code = 10'h1a1;
                10'b01_11011111: reference_code = 10'h18a;
                10'b01_11100000: reference_code = 10'h1c6;
                10'b01_11100001: reference_code = 10'h1d1;
                10'b01_11100010: reference_code = 10'h1d2;
                10'b01_11100011: reference_code = 10'h223;
                10'b01_11100100: reference_code = 10'h1d4;
                10'b01_11100101: reference_code = 10'h225;
                10'b01_11100110: reference_code = 10'h226;
                10'b01_11100111: reference_code = 10'h238;
                10'b01_11101000: reference_code = 10'h1d8;
                10'b01_11101001: reference_code = 10'h229;
                10'b01_11101010: reference_code = 10'h22a;
                10'b01_11101011: reference_code = 10'h04b;
                10'b01_11101100: reference_code = 10'h22c;
                10'b01_11101101: reference_code = 10'h04d;
                10'b01_11101110: reference_code = 10'h04e;
                10'b01_11101111: reference_code = 10'h1c5;
                10'b01_11110000: reference_code = 10'h1c9;
                10'b01_11110001: reference_code = 10'h231;
                10'b01_11110010: reference_code = 10'h232;
                10'b01_11110011: reference_code = 10'h213;
                10'b01_11110100: reference_code = 10'h234;
                10'b01_11110101: reference_code = 10'h215;
                10'b01_11110110: reference_code = 10'h216;
                10'b01_11110111: reference_code = 10'h1e8;
                10'b01_11111000: reference_code = 10'h1cc;
                10'b01_11111001: reference_code = 10'h219;
                10'b01_11111010: reference_code = 10'h21a;
                10'b01_11111011: reference_code = 10'h1e4;
                10'b01_11111100: reference_code = 10'h21c;
                10'b01_11111101: reference_code = 10'h1e2;
                10'b01_11111110: reference_code = 10'h1e1;
                10'b01_11111111: reference_code = 10'h1ca;
                10'b10_00011100: reference_code = 10'h0bc;
                10'b10_00111100: reference_code = 10'h27c;
                10'b10_01011100: reference_code = 10'h2bc;
                10'b10_01111100: reference_code = 10'h33c;
                10'b10_10011100: reference_code = 10'h13c;
                10'b10_10111100: reference_code = 10'h17c;
                10'b10_11011100: reference_code = 10'h1bc;
                10'b10_11110111: reference_code = 10'h057;
                10'b10_11111011: reference_code = 10'h05b;
                10'b10_11111100: reference_code = 10'h07c;
                10'b10_11111101: reference_code = 10'h05d;
                10'b10_11111110: reference_code = 10'h05e;
                10'b11_00011100: reference_code = 10'h343;
                10'b11_00111100: reference_code = 10'h183;
                10'b11_01011100: reference_code = 10'h143;
                10'b11_01111100: reference_code = 10'h0c3;
                10'b11_10011100: reference_code = 10'h2c3;
                10'b11_10111100: reference_code = 10'h283;
                10'b11_11011100: reference_code = 10'h243;
                10'b11_11110111: reference_code = 10'h3a8;
                10'b11_11111011: reference_code = 10'h3a4;
                10'b11_11111100: reference_code = 10'h383;
                10'b11_11111101: reference_code = 10'h3a2;
                10'b11_11111110: reference_code = 10'h3a1;
                default: reference_code = 10'b0;
            endcase
        end
    endfunction

    task send_symbol;
        input [7:0] symbol_data;
        input       symbol_k;
        begin
            @(negedge clk);

            if (rd_encoder !== rd_decoder) begin
                $display("FAIL: Encoder/decoder RD mismatch");
                $finish;
            end

            data_in          = symbol_data;
            k_in             = symbol_k;
            use_injected_code = 1'b0;
            #1;

            if (tx_code !== reference_code(symbol_data, symbol_k, rd_encoder)) begin
                $display("FAIL: Golden code mismatch data=%02x k=%0b RD=%0b code=%03x expected=%03x",
                         symbol_data, symbol_k, rd_encoder, tx_code,
                         reference_code(symbol_data, symbol_k, rd_encoder));
                $finish;
            end

            if (invalid_k !== 1'b0) begin
                $display("FAIL: Valid symbol rejected: data=%02x k=%0b",
                         symbol_data, symbol_k);
                $finish;
            end

            if ((code_invalid !== 1'b0) ||
                (disparity_error !== 1'b0) ||
                (decoded_data !== symbol_data) ||
                (decoded_k !== symbol_k)) begin
                $display("FAIL: Loopback data=%02x k=%0b code=%03x",
                         symbol_data, symbol_k, tx_code);
                $display("decoded=%02x k=%0b invalid=%0b rd_error=%0b RD=%0b",
                         decoded_data, decoded_k, code_invalid,
                         disparity_error, rd_encoder);
                $finish;
            end

            last_tx_code  = tx_code;
            tested_symbols = tested_symbols + 1;

            // Account for exactly one clocked symbol before returning.
            @(posedge clk);
            #1;
        end
    endtask

    task ensure_rd;
        input desired_rd;
        begin
            // D31.1 is always non-neutral and therefore toggles RD.
            while (rd_encoder !== desired_rd)
                send_symbol(8'h3f, 1'b0);
        end
    endtask

    initial begin
        reset            = 1'b1;
        enable           = 1'b0;
        data_in          = 8'h00;
        k_in             = 1'b0;
        use_injected_code = 1'b0;
        injected_code    = 10'h000;
        tested_symbols   = 0;

        repeat (2) @(negedge clk);
        reset  = 1'b0;
        enable = 1'b1;

        // Independent known-code checks in standard transmission bit order.
        send_symbol(8'h00, 1'b0); // D0.0, RD-
        if (last_tx_code !== 10'h0b9) begin
            $display("FAIL: D0.0 RD- code=%03x, expected 0b9", last_tx_code);
            $finish;
        end

        ensure_rd(1'b1);
        send_symbol(8'h00, 1'b0); // D0.0, RD+
        if (last_tx_code !== 10'h346) begin
            $display("FAIL: D0.0 RD+ code=%03x, expected 346", last_tx_code);
            $finish;
        end

        ensure_rd(1'b0);
        send_symbol(8'hbc, 1'b1); // K28.5, RD-
        if (last_tx_code !== 10'h17c) begin
            $display("FAIL: K28.5 RD- code=%03x, expected 17c", last_tx_code);
            $finish;
        end

        ensure_rd(1'b1);
        send_symbol(8'hbc, 1'b1); // K28.5, RD+
        if (last_tx_code !== 10'h283) begin
            $display("FAIL: K28.5 RD+ code=%03x, expected 283", last_tx_code);
            $finish;
        end

        $display("PASS: Directed standard-code and K28.5 checks");

        // Exhaustive data and control loopback in both initial RD states.
        for (rd_wanted = 0; rd_wanted < 2; rd_wanted = rd_wanted + 1) begin
            for (i = 0; i < 256; i = i + 1) begin
                ensure_rd(rd_wanted[0]);
                send_symbol(i[7:0], 1'b0);
            end

            for (i = 0; i < 12; i = i + 1) begin
                ensure_rd(rd_wanted[0]);
                send_symbol(control_value(i), 1'b1);
            end
        end

        $display("PASS: All 256 data symbols and 12 controls in both RD states");

        // Invalid K input must be flagged and must not alter RD.
        @(negedge clk);
        data_in = 8'h00;
        k_in    = 1'b1;
        saved_rd = rd_encoder;
        #1;
        if (invalid_k !== 1'b1) begin
            $display("FAIL: Invalid K input was not flagged");
            $finish;
        end

        @(negedge clk);
        k_in = 1'b0;
        if (rd_encoder !== saved_rd) begin
            $display("FAIL: Invalid K input changed running disparity");
            $finish;
        end

        $display("PASS: Invalid control input handling");

        // Reset both ends before directed decoder error tests.
        reset = 1'b1;
        @(negedge clk);
        reset = 1'b0;

        // All-zero is not a valid 8b/10b symbol.
        use_injected_code = 1'b1;
        injected_code     = 10'h000;
        #1;
        if ((code_invalid !== 1'b1) || (disparity_error !== 1'b0)) begin
            $display("FAIL: Invalid line code was not identified correctly");
            $finish;
        end

        // K28.5 RD+ is a valid code, but illegal when decoder RD is negative.
        @(negedge clk);
        injected_code = 10'h283;
        #1;
        if ((code_invalid !== 1'b0) || (disparity_error !== 1'b1) ||
            (decoded_data !== 8'hbc) || (decoded_k !== 1'b1)) begin
            $display("FAIL: Running-disparity violation was not identified");
            $finish;
        end

        @(negedge clk);
        if (rd_decoder !== 1'b0) begin
            $display("FAIL: Erroneous code changed decoder running disparity");
            $finish;
        end
        use_injected_code = 1'b0;

        $display("PASS: Invalid-code and disparity-error detection");
        $display("ALL 8B/10B TESTS PASSED (%0d loopback symbols)",
                 tested_symbols);
        $finish;
    end

    initial begin
        #200000;
        $display("FAIL: Testbench timeout");
        $finish;
    end

endmodule

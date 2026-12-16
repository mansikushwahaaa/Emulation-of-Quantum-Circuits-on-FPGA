`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
module tb_precision_compare;

    // 8-bit version
    wire signed [7:0] out8_a_re, out8_a_im, out8_b_re, out8_b_im;
    hadamard_stage_configurable #(8, 6, 8'sd45) TEST8 (
        .a_re(8'sd64), .a_im(8'sd0), .b_re(8'sd0), .b_im(8'sd0),
        .out_a_re(out8_a_re), .out_a_im(out8_a_im), .out_b_re(out8_b_re), .out_b_im(out8_b_im)
    );

    // 16-bit version (same as Stage 2)
    wire signed [15:0] out16_a_re, out16_a_im, out16_b_re, out16_b_im;
    hadamard_stage_configurable #(16, 14, 16'sd11585) TEST16 (
        .a_re(16'sd16384), .a_im(16'sd0), .b_re(16'sd0), .b_im(16'sd0),
        .out_a_re(out16_a_re), .out_a_im(out16_a_im), .out_b_re(out16_b_re), .out_b_im(out16_b_im)
    );

    // 24-bit version
    wire signed [23:0] out24_a_re, out24_a_im, out24_b_re, out24_b_im;
    hadamard_stage_configurable #(24, 22, 24'sd2965822) TEST24 (
        .a_re(24'sd4194304), .a_im(24'sd0), .b_re(24'sd0), .b_im(24'sd0),
        .out_a_re(out24_a_re), .out_a_im(out24_a_im), .out_b_re(out24_b_re), .out_b_im(out24_b_im)
    );

    initial begin
        #10;
        $display("8-bit  result = %d  (as a fraction: %f)", out8_a_re,  out8_a_re/64.0);
        $display("16-bit result = %d  (as a fraction: %f)", out16_a_re, out16_a_re/16384.0);
        $display("24-bit result = %d  (as a fraction: %f)", out24_a_re, out24_a_re/4194304.0);
        $display("Real answer should be: 0.707107");
        $finish;
    end
endmodule

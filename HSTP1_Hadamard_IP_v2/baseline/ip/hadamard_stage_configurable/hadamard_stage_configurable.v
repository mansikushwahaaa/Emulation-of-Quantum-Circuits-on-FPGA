`timescale 1ns / 1ps

module fixed_mult_configurable #(
    parameter WIDTH = 24,
    parameter FRAC_BITS = 22
)(
    input  signed [WIDTH:0] a,
    input  signed [WIDTH-1:0] b,
    output signed [WIDTH-1:0] result
);
    wire signed [2*WIDTH:0] full_product;

    assign full_product = a * b;
    assign result = full_product >>> FRAC_BITS;
endmodule

module hadamard_stage_configurable #(
    parameter WIDTH = 24,
    parameter FRAC_BITS = 22,
    parameter signed [WIDTH-1:0] INV_SQRT2 = 24'sd2965822
)(
    input  signed [WIDTH-1:0] a_re, a_im,
    input  signed [WIDTH-1:0] b_re, b_im,

    output signed [WIDTH-1:0] out_a_re, out_a_im,
    output signed [WIDTH-1:0] out_b_re, out_b_im
);

    wire signed [WIDTH:0] sum_re, sum_im;
    wire signed [WIDTH:0] diff_re, diff_im;

    assign sum_re  = {a_re[WIDTH-1], a_re} + {b_re[WIDTH-1], b_re};
    assign sum_im  = {a_im[WIDTH-1], a_im} + {b_im[WIDTH-1], b_im};

    assign diff_re = {a_re[WIDTH-1], a_re} - {b_re[WIDTH-1], b_re};
    assign diff_im = {a_im[WIDTH-1], a_im} - {b_im[WIDTH-1], b_im};

    fixed_mult_configurable #(WIDTH, FRAC_BITS) M1 (
        .a(sum_re), .b(INV_SQRT2), .result(out_a_re)
    );

    fixed_mult_configurable #(WIDTH, FRAC_BITS) M2 (
        .a(sum_im), .b(INV_SQRT2), .result(out_a_im)
    );

    fixed_mult_configurable #(WIDTH, FRAC_BITS) M3 (
        .a(diff_re), .b(INV_SQRT2), .result(out_b_re)
    );

    fixed_mult_configurable #(WIDTH, FRAC_BITS) M4 (
        .a(diff_im), .b(INV_SQRT2), .result(out_b_im)
    );

endmodule
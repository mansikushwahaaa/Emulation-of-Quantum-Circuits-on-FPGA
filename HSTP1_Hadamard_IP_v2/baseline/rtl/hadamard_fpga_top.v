`timescale 1ns / 1ps

module hadamard_fpga_top (
    input  wire [1:0] sw,
    output wire [3:0] led
);

    localparam WIDTH = 24;
    localparam FRAC_BITS = 22;
    localparam signed [WIDTH-1:0] INV_SQRT2 = 24'sd2965822;
    localparam signed [WIDTH-1:0] ONE = 24'sd4194304;

    wire signed [WIDTH-1:0] a_re, a_im, b_re, b_im;
    wire signed [WIDTH-1:0] out_a_re, out_a_im;
    wire signed [WIDTH-1:0] out_b_re, out_b_im;

    assign a_re = sw[0] ? ONE : 0;
    assign a_im = 0;
    assign b_re = sw[1] ? ONE : 0;
    assign b_im = 0;

    hadamard_stage_configurable #(
        .WIDTH(WIDTH),
        .FRAC_BITS(FRAC_BITS),
        .INV_SQRT2(INV_SQRT2)
    ) hadamard_inst (
        .a_re(a_re),
        .a_im(a_im),
        .b_re(b_re),
        .b_im(b_im),
        .out_a_re(out_a_re),
        .out_a_im(out_a_im),
        .out_b_re(out_b_re),
        .out_b_im(out_b_im)
    );

    assign led[0] = (out_a_re != 0);
    assign led[1] = (out_b_re != 0);
    assign led[2] = out_a_re[23];
    assign led[3] = out_b_re[23];

endmodule

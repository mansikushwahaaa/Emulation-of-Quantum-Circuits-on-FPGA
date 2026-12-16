`timescale 1ns / 1ps

module probability_calculator(
    input  signed [15:0] amp_re,
    input  signed [15:0] amp_im,
    output signed [15:0] probability
);
    wire signed [15:0] re_squared, im_squared;

    fixed_mult M1(.a(amp_re), .b(amp_re), .result(re_squared));
    fixed_mult M2(.a(amp_im), .b(amp_im), .result(im_squared));

    assign probability = re_squared + im_squared;
endmodule

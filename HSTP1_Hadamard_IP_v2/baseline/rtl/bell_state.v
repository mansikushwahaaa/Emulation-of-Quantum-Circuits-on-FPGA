`timescale 1ns / 1ps
// bell_state.v
// Fixed-point scale: 16384 = 1.0   (this format is called Q2.14)
module fixed_mult(
    input  signed [15:0] a,
    input  signed [15:0] b,
    output signed [15:0] result
);
    wire signed [31:0] full_product;
    assign full_product = a * b;
    assign result = full_product >>> 14;   // rescale back down
endmodule
module hadamard_stage(
    input  signed [15:0] a_re, a_im,
    input  signed [15:0] b_re, b_im,
    output signed [15:0] out_a_re, out_a_im,
    output signed [15:0] out_b_re, out_b_im
);
    // 11585 = 0.7071 x 16384  (this is 1/sqrt(2), the Hadamard gate's number)
    localparam signed [15:0] INV_SQRT2 = 16'sd11585;
    wire signed [15:0] sum_re, sum_im, diff_re, diff_im;
    assign sum_re  = a_re + b_re;
    assign sum_im  = a_im + b_im;
    assign diff_re = a_re - b_re;
    assign diff_im = a_im - b_im;
    fixed_mult M1(.a(sum_re),  .b(INV_SQRT2), .result(out_a_re));
    fixed_mult M2(.a(sum_im),  .b(INV_SQRT2), .result(out_a_im));
    fixed_mult M3(.a(diff_re), .b(INV_SQRT2), .result(out_b_re));
    fixed_mult M4(.a(diff_im), .b(INV_SQRT2), .result(out_b_im));
endmodule
 
module bell_state_emulator(
    output signed [15:0] amp0_re, amp0_im,   // this will represent state 00
    output signed [15:0] amp1_re, amp1_im,   // this will represent state 01
    output signed [15:0] amp2_re, amp2_im,   // this will represent state 10
    output signed [15:0] amp3_re, amp3_im    // this will represent state 11
);
    localparam signed [15:0] START = 16'sd16384;  // this means "1.0" = definitely state 00 to begin with
    localparam signed [15:0] ZERO  = 16'sd0;
    wire signed [15:0] h0_re, h0_im, h1_re, h1_im;
    wire signed [15:0] h2_re, h2_im, h3_re, h3_im;
    // Apply Hadamard gate (the "spinning coin" gate)
    hadamard_stage HAD1(.a_re(START), .a_im(ZERO), .b_re(ZERO), .b_im(ZERO),
                         .out_a_re(h0_re), .out_a_im(h0_im), .out_b_re(h1_re), .out_b_im(h1_im));
    hadamard_stage HAD2(.a_re(ZERO), .a_im(ZERO), .b_re(ZERO), .b_im(ZERO),
                         .out_a_re(h2_re), .out_a_im(h2_im), .out_b_re(h3_re), .out_b_im(h3_im));
    // Apply CNOT gate (the "linking" gate) -- this just swaps two wires around
    assign amp0_re = h0_re;  assign amp0_im = h0_im;
    assign amp1_re = h3_re;  assign amp1_im = h3_im;
    assign amp2_re = h2_re;  assign amp2_im = h2_im;
    assign amp3_re = h1_re;  assign amp3_im = h1_im;
endmodule
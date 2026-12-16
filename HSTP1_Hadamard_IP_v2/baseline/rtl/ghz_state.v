`timescale 1ns / 1ps
// ghz_state.v
// 3-qubit GHZ state emulator
module ghz_state_emulator(
    output signed [15:0] amp0_re,
    output signed [15:0] amp1_re,
    output signed [15:0] amp2_re,
    output signed [15:0] amp3_re,
    output signed [15:0] amp4_re,
    output signed [15:0] amp5_re,
    output signed [15:0] amp6_re,
    output signed [15:0] amp7_re
);
    localparam signed [15:0] START = 16'sd16384;
    localparam signed [15:0] ZERO  = 16'sd0;
    wire signed [15:0] h0;
    wire signed [15:0] h1;
    wire signed [15:0] h2;
    wire signed [15:0] h3;
    wire signed [15:0] h4;
    wire signed [15:0] h5;
    wire signed [15:0] h6;
    wire signed [15:0] h7;

    wire signed [15:0] s0;
    wire signed [15:0] s1;
    wire signed [15:0] s2;
    wire signed [15:0] s3;
    wire signed [15:0] s4;
    wire signed [15:0] s5;
    wire signed [15:0] s6;
    wire signed [15:0] s7;

    wire signed [15:0] h0_im;
    wire signed [15:0] h1_im;
    wire signed [15:0] h2_im;
    wire signed [15:0] h3_im;
    wire signed [15:0] h4_im;
    wire signed [15:0] h5_im;
    wire signed [15:0] h6_im;
    wire signed [15:0] h7_im;


    // ============================================================
    // STEP 1: Hadamard gate on qubit 0
    // ============================================================

    hadamard_stage HAD0(
        .a_re(START),
        .a_im(ZERO),
        .b_re(ZERO),
        .b_im(ZERO),
        .out_a_re(h0),
        .out_a_im(h0_im),
        .out_b_re(h1),
        .out_b_im(h1_im)
    );

    hadamard_stage HAD1(
        .a_re(ZERO),
        .a_im(ZERO),
        .b_re(ZERO),
        .b_im(ZERO),
        .out_a_re(h2),
        .out_a_im(h2_im),
        .out_b_re(h3),
        .out_b_im(h3_im)
    );

    hadamard_stage HAD2(
        .a_re(ZERO),
        .a_im(ZERO),
        .b_re(ZERO),
        .b_im(ZERO),
        .out_a_re(h4),
        .out_a_im(h4_im),
        .out_b_re(h5),
        .out_b_im(h5_im)
    );

    hadamard_stage HAD3(
        .a_re(ZERO),
        .a_im(ZERO),
        .b_re(ZERO),
        .b_im(ZERO),
        .out_a_re(h6),
        .out_a_im(h6_im),
        .out_b_re(h7),
        .out_b_im(h7_im)
    );


    // ============================================================
    // STEP 2: CNOT(q0 -> q1)
    // ============================================================

    assign s0 = h0;
    assign s1 = h3;
    assign s2 = h2;
    assign s3 = h1;

    assign s4 = h4;
    assign s5 = h7;
    assign s6 = h6;
    assign s7 = h5;
    // ============================================================
    // STEP 3: CNOT(q1 -> q2)
    // ============================================================
    assign amp0_re = s0;
    assign amp1_re = s1;
    assign amp2_re = s6;
    assign amp3_re = s7;

    assign amp4_re = s4;
    assign amp5_re = s5;
    assign amp6_re = s2;
    assign amp7_re = s3;

endmodule

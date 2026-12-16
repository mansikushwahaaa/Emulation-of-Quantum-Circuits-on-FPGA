`timescale 1ns / 1ps
// ============================================================================
// tb_baseline_stages.v - self-checking replacement for the baseline Stage 1-5
// testbenches. Same UNCHANGED design files, same stimulus, but every printed
// value is now compared automatically (PASS/FAIL counters), and coverage is
// extended: full adder vs. A+B+Cin, imaginary outputs of Bell/GHZ, complex
// amplitude in the probability calculator, and the negative (H|1>) path plus
// imaginary path of the configurable Hadamard at 8/16/24 bits.
// ============================================================================
module tb_baseline_stages;
    integer pass = 0, fail = 0, i;
    task check(input c, input [8*48-1:0] msg);
        begin if (c) pass = pass + 1; else begin fail = fail + 1; $display("FAIL: %0s", msg); end end
    endtask

    // ---- Stage 1: quantum full adder -----------------------------------
    reg A, B, Cin; wire Sum, Cout;
    quantum_full_adder FA (.A(A), .B(B), .Cin(Cin), .Sum(Sum), .Cout(Cout));

    // ---- Stage 2/3: Bell and GHZ ---------------------------------------
    wire signed [15:0] b0r, b0i, b1r, b1i, b2r, b2i, b3r, b3i;
    bell_state_emulator BS (.amp0_re(b0r), .amp0_im(b0i), .amp1_re(b1r), .amp1_im(b1i),
                            .amp2_re(b2r), .amp2_im(b2i), .amp3_re(b3r), .amp3_im(b3i));
    wire signed [15:0] g0, g1, g2, g3, g4, g5, g6, g7;
    ghz_state_emulator GHZ (.amp0_re(g0), .amp1_re(g1), .amp2_re(g2), .amp3_re(g3),
                            .amp4_re(g4), .amp5_re(g5), .amp6_re(g6), .amp7_re(g7));

    // ---- Stage 4: probability ------------------------------------------
    reg signed [15:0] pr, pi; wire signed [15:0] prob;
    probability_calculator PC (.amp_re(pr), .amp_im(pi), .probability(prob));

    // ---- Stage 5: configurable Hadamard, 8/16/24 bit --------------------
    reg signed [7:0]  a8r, a8i, b8r, b8i;    wire signed [7:0]  o8ar, o8ai, o8br, o8bi;
    reg signed [15:0] a16r, a16i, b16r, b16i; wire signed [15:0] o16ar, o16ai, o16br, o16bi;
    reg signed [23:0] a24r, a24i, b24r, b24i; wire signed [23:0] o24ar, o24ai, o24br, o24bi;
    hadamard_stage_configurable #(8, 6, 8'sd45) H8 (.a_re(a8r), .a_im(a8i), .b_re(b8r), .b_im(b8i),
        .out_a_re(o8ar), .out_a_im(o8ai), .out_b_re(o8br), .out_b_im(o8bi));
    hadamard_stage_configurable #(16, 14, 16'sd11585) H16 (.a_re(a16r), .a_im(a16i), .b_re(b16r), .b_im(b16i),
        .out_a_re(o16ar), .out_a_im(o16ai), .out_b_re(o16br), .out_b_im(o16bi));
    hadamard_stage_configurable #(24, 22, 24'sd2965822) H24 (.a_re(a24r), .a_im(a24i), .b_re(b24r), .b_im(b24i),
        .out_a_re(o24ar), .out_a_im(o24ai), .out_b_re(o24br), .out_b_im(o24bi));

    initial begin
        // Stage 1 - all eight rows against binary addition
        for (i = 0; i < 8; i = i + 1) begin
            {A, B, Cin} = i[2:0]; #10;
            check({Cout, Sum} == A + B + Cin, "full adder row");
            $display("FA  %b %b %b -> Sum=%b Cout=%b", A, B, Cin, Sum, Cout);
        end
        // Stage 2 - all 8 outputs incl. imaginary parts
        check(b0r == 11585 && b3r == 11585 && b1r == 0 && b2r == 0, "Bell real parts");
        check(b0i == 0 && b1i == 0 && b2i == 0 && b3i == 0, "Bell imaginary parts");
        // Stage 3
        check(g0 == 11585 && g7 == 11585 && g1 == 0 && g2 == 0 && g3 == 0 && g4 == 0 &&
              g5 == 0 && g6 == 0, "GHZ amplitudes");
        // Stage 4 - Bell amplitude, zero, complex amplitude (0.5+0.5i -> 0.5)
        pr = 11585; pi = 0;    #10; check(prob == 8191, "P(|00>) = 8191 (truncation)");
        pr = 0;     pi = 0;    #10; check(prob == 0, "P(0) = 0");
        pr = 8192;  pi = 8192; #10; check(prob == 8192, "P(0.5+0.5i) = 0.5");
        pr = 0;     pi = -16384; #10; check(prob == 16384, "P(-i) = 1.0");
        // Stage 5 - H|0>, H|1> (negative path), and i|0> (imaginary path)
        a8r = 64; a8i = 0; b8r = 0; b8i = 0;  a16r = 16384; a16i = 0; b16r = 0; b16i = 0;
        a24r = 4194304; a24i = 0; b24r = 0; b24i = 0; #10;
        check(o8ar == 45 && o8br == 45 && o16ar == 11585 && o16br == 11585 &&
              o24ar == 2965822 && o24br == 2965822, "H|0> at 8/16/24 bit");
        $display("H|0> : 8-bit %0d  16-bit %0d  24-bit %0d", o8ar, o16ar, o24ar);
        a8r = 0; b8r = 64; a16r = 0; b16r = 16384; a24r = 0; b24r = 4194304; #10;
        check(o8ar == 45 && o8br == -45 && o16ar == 11585 && o16br == -11585 &&
              o24ar == 2965822 && o24br == -2965822, "H|1> negative path");
        $display("H|1> : out_b 8-bit %0d  16-bit %0d  24-bit %0d", o8br, o16br, o24br);
        b8r = 0; a8i = 64; b16r = 0; a16i = 16384; b24r = 0; a24i = 4194304; #10;
        check(o8ai == 45 && o8bi == 45 && o16ai == 11585 && o16bi == 11585 &&
              o24ai == 2965822 && o24bi == 2965822 && o16ar == 0 && o24br == 0, "H(i|0>) imaginary path");

        $display("tb_baseline_stages: %0d PASSED, %0d FAILED", pass, fail);
        if (fail == 0) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
endmodule

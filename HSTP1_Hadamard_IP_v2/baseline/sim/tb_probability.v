`timescale 1ns / 1ps

module tb_probability_calculator;
    reg  signed [15:0] amp_re, amp_im;
    wire signed [15:0] probability;

    probability_calculator UUT(.amp_re(amp_re), .amp_im(amp_im), .probability(probability));

    initial begin
        amp_re = 16'sd11585; amp_im = 16'sd0;  // the |00> amplitude from Stage 2
        #10;
        $display("amplitude=11585 -> probability=%d (expect ~8192, meaning 0.5)", probability);

        amp_re = 16'sd0; amp_im = 16'sd0;       // the |01> amplitude (should never happen)
        #10;
        $display("amplitude=0 -> probability=%d (expect 0)", probability);
        $finish;
    end
endmodule


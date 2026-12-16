`timescale 1ns / 1ps
// tb_ghz_state.v
module tb_ghz_state_emulator;
    wire signed [15:0] amp0_re;
    wire signed [15:0] amp1_re;
    wire signed [15:0] amp2_re;
    wire signed [15:0] amp3_re;
    wire signed [15:0] amp4_re;
    wire signed [15:0] amp5_re;
    wire signed [15:0] amp6_re;
    wire signed [15:0] amp7_re;
    ghz_state_emulator UUT(
        .amp0_re(amp0_re),
        .amp1_re(amp1_re),
        .amp2_re(amp2_re),
        .amp3_re(amp3_re),
        .amp4_re(amp4_re),
        .amp5_re(amp5_re),
        .amp6_re(amp6_re),
        .amp7_re(amp7_re)
    );
    initial begin
        #10;
        $display(
            "000:%d 001:%d 010:%d 011:%d 100:%d 101:%d 110:%d 111:%d",
            amp0_re,
            amp1_re,
            amp2_re,
            amp3_re,
            amp4_re,
            amp5_re,
            amp6_re,
            amp7_re
        );
        if (
            amp0_re == 11585 &&
            amp7_re == 11585 &&
            amp1_re == 0 &&
            amp2_re == 0 &&
            amp3_re == 0 &&
            amp4_re == 0 &&
            amp5_re == 0 &&
            amp6_re == 0
        )
            $display("SUCCESS! Matches the GHZ state.");
        else
            $display("Something's wrong.");
        $finish;
    end
endmodule

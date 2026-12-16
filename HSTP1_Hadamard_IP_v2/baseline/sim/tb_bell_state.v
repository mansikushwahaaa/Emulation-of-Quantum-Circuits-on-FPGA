`timescale 1ns / 1ps
// tb_bell_state.v
module tb_bell_state_emulator;
    wire signed [15:0] amp0_re, amp0_im, amp1_re, amp1_im;
    wire signed [15:0] amp2_re, amp2_im, amp3_re, amp3_im;
 
    bell_state_emulator UUT(
        .amp0_re(amp0_re), .amp0_im(amp0_im),
        .amp1_re(amp1_re), .amp1_im(amp1_im),
        .amp2_re(amp2_re), .amp2_im(amp2_im),
        .amp3_re(amp3_re), .amp3_im(amp3_im)
    );
 
    initial begin
        #10;
        $display("state 00 -> amplitude number = %d", amp0_re);
        $display("state 01 -> amplitude number = %d", amp1_re);
        $display("state 10 -> amplitude number = %d", amp2_re);
        $display("state 11 -> amplitude number = %d", amp3_re);
 
        if (amp0_re == 11585 && amp3_re == 11585 && amp1_re == 0 && amp2_re == 0)
            $display("SUCCESS! This matches the Bell state.");
        else
            $display("Something's wrong, numbers don't match.");
        $finish;
    end
endmodule
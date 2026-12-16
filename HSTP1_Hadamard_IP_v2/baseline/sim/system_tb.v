`timescale 1ns / 1ps

module system_tb;

    reg signed [23:0] a_re_0, a_im_0;
    reg signed [23:0] b_re_0, b_im_0;

    wire signed [23:0] out_a_re_0, out_a_im_0;
    wire signed [23:0] out_b_re_0, out_b_im_0;

    hadamard_ip_wrapper dut (
        .a_re_0(a_re_0),
        .a_im_0(a_im_0),
        .b_re_0(b_re_0),
        .b_im_0(b_im_0),
        .out_a_re_0(out_a_re_0),
        .out_a_im_0(out_a_im_0),
        .out_b_re_0(out_b_re_0),
        .out_b_im_0(out_b_im_0)
    );
    

    initial begin
        a_re_0 = 0;
        a_im_0 = 0;
        b_re_0 = 0;
        b_im_0 = 0;

        // Test H|0> = (|0> + |1>)/sqrt(2)
        #20;
        a_im_0 = 24'sd4194304;

        // Test H|1> = (|0> - |1>)/sqrt(2)
        #20;
        a_im_0 = 0;
        b_im_0 = 24'sd4194304;

        #20;
        b_im_0 = 0;

        #20;
        $display("Block Design simulation completed.");
        $finish;
    end

    initial begin
        $monitor("Time=%0t | A=(%0d,%0d) B=(%0d,%0d) | OutA=(%0d,%0d) OutB=(%0d,%0d)",
            $time,
            a_re_0, a_im_0,
            b_re_0, b_im_0,
            out_a_re_0, out_a_im_0,
            out_b_re_0, out_b_im_0
        );
    end

endmodule
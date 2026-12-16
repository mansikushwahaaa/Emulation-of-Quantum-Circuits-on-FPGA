`timescale 1ns / 1ps
// ============================================================================
// tb_hadamard_ip_bd.v - corrected block-design testbench (replaces system_tb.v)
// system_tb.v drove only the IMAGINARY ports (a_im_0 / b_im_0), while the
// report (Table 7.2) described the vectors as real inputs. This testbench
// drives the REAL path and the IMAGINARY path and checks both automatically.
// In Vivado the block-design wrapper is used (define USE_BD_WRAPPER, set by
// scripts/create_project.tcl); otherwise the same IP source is instantiated.
// ============================================================================
module tb_hadamard_ip_bd;
    reg  signed [23:0] a_re, a_im, b_re, b_im;
    wire signed [23:0] oar, oai, obr, obi;
`ifdef USE_BD_WRAPPER
    hadamard_ip_wrapper dut (.a_re_0(a_re), .a_im_0(a_im), .b_re_0(b_re), .b_im_0(b_im),
        .out_a_re_0(oar), .out_a_im_0(oai), .out_b_re_0(obr), .out_b_im_0(obi));
`else
    hadamard_stage_configurable #(24, 22, 24'sd2965822) dut (.a_re(a_re), .a_im(a_im), .b_re(b_re),
        .b_im(b_im), .out_a_re(oar), .out_a_im(oai), .out_b_re(obr), .out_b_im(obi));
`endif
    integer pass = 0, fail = 0;
    localparam signed [23:0] ONE = 24'sd4194304, K = 24'sd2965822;
    task vec(input signed [23:0] ar, ai, br, bi, input signed [23:0] ear, eai, ebr, ebi, input [8*24-1:0] name);
        begin
            a_re = ar; a_im = ai; b_re = br; b_im = bi; #20;
            if (oar == ear && oai == eai && obr == ebr && obi == ebi) pass = pass + 1;
            else fail = fail + 1;
            $display("%0s : A=(%0d,%0d) B=(%0d,%0d) -> OutA=(%0d,%0d) OutB=(%0d,%0d)",
                     name, ar, ai, br, bi, oar, oai, obr, obi);
        end
    endtask
    initial begin
        vec(0, 0, 0, 0,     0, 0, 0, 0,           "zero");
        vec(ONE, 0, 0, 0,   K, 0, K, 0,           "H|0>  real");
        vec(0, 0, ONE, 0,   K, 0, -K, 0,          "H|1>  real");
        vec(0, ONE, 0, 0,   0, K, 0, K,           "H(i|0>) imag");
        vec(0, 0, 0, ONE,   0, K, 0, -K,          "H(i|1>) imag");
        vec(ONE, 0, ONE, 0, 2*K, 0, 0, 0,         "a=b=1 guard bit");
        $display("tb_hadamard_ip_bd: %0d PASSED, %0d FAILED", pass, fail);
        if (fail == 0) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
endmodule

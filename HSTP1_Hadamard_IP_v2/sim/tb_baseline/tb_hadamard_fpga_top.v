`timescale 1ns / 1ps
// tb_hadamard_fpga_top.v - first testbench for the UNCHANGED board wrapper
// (Report Table 7.3 was "derived from the RTL"; this turns it into evidence)
module tb_hadamard_fpga_top;
    reg [1:0] sw; wire [3:0] led;
    hadamard_fpga_top dut (.sw(sw), .led(led));
    integer pass = 0, fail = 0, k;
    reg [3:0] exp_led [0:3];
    initial begin
        exp_led[0] = 4'b0000;   // a=0 b=0
        exp_led[1] = 4'b0011;   // H|0> : both outputs +, nonzero
        exp_led[2] = 4'b1011;   // H|1> : output b negative -> led[3]
        exp_led[3] = 4'b0001;   // a=b=1 (unnormalised): out_a=1.414, out_b=0
        for (k = 0; k < 4; k = k + 1) begin
            sw = k; #10;
            if (led == exp_led[k]) pass = pass + 1; else fail = fail + 1;
            $display("sw=%b -> led=%b (expect %b) out_a_re=%0d out_b_re=%0d", sw, led, exp_led[k],
                     dut.out_a_re, dut.out_b_re);
        end
        $display("tb_hadamard_fpga_top: %0d PASSED, %0d FAILED", pass, fail);
        if (fail == 0) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
endmodule

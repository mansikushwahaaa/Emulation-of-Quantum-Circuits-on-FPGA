`timescale 1ns / 1ps
// tb_probability_pipe.v - Born rule on streamed state vectors, truncate vs round
module tb_probability_pipe;
    reg clk = 0, rst = 1; always #5 clk = ~clk;
    reg v = 0, last = 0; reg [7:0] idx = 0; reg signed [15:0] re = 0, im = 0;
    wire ov0, ol0, ov1, ol1; wire [7:0] ox0, ox1; wire [16:0] p0, p1; wire [23:0] s0, s1;
    probability_calculator_pipe #(.ROUND_MODE(0)) PT (.clk(clk), .rst(rst), .in_valid(v), .in_last(last),
        .in_idx(idx), .amp_re(re), .amp_im(im), .out_valid(ov0), .out_last(ol0), .out_idx(ox0),
        .probability(p0), .sum_prob(s0));
    probability_calculator_pipe #(.ROUND_MODE(1)) PR (.clk(clk), .rst(rst), .in_valid(v), .in_last(last),
        .in_idx(idx), .amp_re(re), .amp_im(im), .out_valid(ov1), .out_last(ol1), .out_idx(ox1),
        .probability(p1), .sum_prob(s1));
    integer pass = 0, fail = 0, n = 0;
    reg [16:0] et [0:7]; reg [16:0] er [0:7];
    always @(posedge clk) if (!rst && ov0) begin
        if (p0 == et[n] && p1 == er[n] && ox0 == n && ox1 == n) pass = pass + 1;
        else begin fail = fail + 1; $display("FAIL idx %0d: trunc %0d round %0d", n, p0, p1); end
        if (ol0) begin
            $display("  vector end: sum P trunc = %0d, round = %0d (16384 = 1.0)", s0, s1);
            if (n == 3) begin if (s0 == 16382 && s1 == 16384) pass = pass + 1; else fail = fail + 1; end
            if (n == 7) begin if (s1 == 16384) pass = pass + 1; else fail = fail + 1; end
        end
        n = n + 1;
    end
    task put(input [7:0] i, input signed [15:0] r, input signed [15:0] m, input l);
        begin @(negedge clk); v = 1; idx = i; re = r; im = m; last = l; end
    endtask
    initial begin
        // Bell vector (11585,0,0,11585): baseline gives 8191, rounding gives 8192
        et[0]=8191; er[0]=8192; et[1]=0; er[1]=0; et[2]=0; er[2]=0; et[3]=8191; er[3]=8192;
        // complex vector: (1+i)/2 on |0>, (1-i)/2 on |1>... 4 amps of 0.5+0.5i -> 0.125? use exact values
        et[4]=8192; er[4]=8192; et[5]=4096; er[5]=4096; et[6]=4096; er[6]=4096; et[7]=0; er[7]=0;
        repeat (2) @(posedge clk); @(negedge clk) rst = 0;
        put(0, 11585, 0, 0); put(1, 0, 0, 0); put(2, 0, 0, 0); put(3, 11585, 0, 1);
        put(4, 8192, 8192, 0); put(5, 0, -8192, 0); put(6, -8192, 0, 0); put(7, 0, 0, 1);
        @(negedge clk) v = 0;
        repeat (6) @(posedge clk);
        $display("tb_probability_pipe: %0d PASSED, %0d FAILED", pass, fail);
        if (fail == 0 && n == 8) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
endmodule

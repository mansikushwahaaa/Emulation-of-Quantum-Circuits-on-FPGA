`timescale 1ns / 1ps
// tb_full_adder_pipe.v - exhaustive, back-to-back streaming check of
// quantum_full_adder_pipe (8 cases) and reversible_adder_nbit N=4 (512 cases)
module tb_full_adder_pipe;
    reg clk = 0, rst = 1; always #5 clk = ~clk;
    reg v1 = 0, A = 0, B = 0, C = 0;       wire o1, S, Co;
    reg v4 = 0; reg [3:0] a4 = 0, b4 = 0; reg c4 = 0; wire o4, co4; wire [3:0] s4;
    quantum_full_adder_pipe U1 (.clk(clk), .rst(rst), .in_valid(v1), .A(A), .B(B), .Cin(C),
                                .out_valid(o1), .Sum(S), .Cout(Co));
    reversible_adder_nbit #(.N(4)) U4 (.clk(clk), .rst(rst), .in_valid(v4), .a(a4), .b(b4), .cin(c4),
                                .out_valid(o4), .sum(s4), .cout(co4));
    integer pass = 0, fail = 0, n1 = 0, n4 = 0, i;
    reg [2:0] e1 [0:7]; reg [8:0] e4 [0:511];
    always @(posedge clk) if (!rst) begin
        if (o1) begin
            if ({Co, S} == e1[n1][1:0]) pass = pass + 1;
            else begin fail = fail + 1; $display("FAIL 1-bit case %0d", n1); end
            n1 = n1 + 1;
        end
        if (o4) begin
            if ({co4, s4} == e4[n4][4:0]) pass = pass + 1;
            else begin fail = fail + 1; $display("FAIL 4-bit case %0d got %b", n4, {co4, s4}); end
            n4 = n4 + 1;
        end
    end
    initial begin
        for (i = 0; i < 8; i = i + 1)   e1[i] = i[2] + i[1] + i[0];
        for (i = 0; i < 512; i = i + 1) e4[i] = i[3:0] + i[7:4] + i[8];
        repeat (2) @(posedge clk); @(negedge clk) rst = 0;
        for (i = 0; i < 512; i = i + 1) begin
            @(negedge clk);
            v4 = 1; a4 = i[3:0]; b4 = i[7:4]; c4 = i[8];
            v1 = (i < 8); {A, B, C} = i[2:0];
        end
        @(negedge clk) begin v1 = 0; v4 = 0; end
        repeat (10) @(posedge clk);
        $display("tb_full_adder_pipe: 1-bit %0d/8, 4-bit %0d/512 : %0d PASSED, %0d FAILED", n1, n4, pass, fail);
        if (fail == 0 && n1 == 8 && n4 == 512) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
endmodule

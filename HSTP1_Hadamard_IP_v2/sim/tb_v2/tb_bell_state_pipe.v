`timescale 1ns / 1ps
// tb_bell_state_pipe.v - all four Bell states, streamed back-to-back
module tb_bell_state_pipe;
    reg clk = 0, rst = 1; always #5 clk = ~clk;
    reg start = 0; reg [1:0] sel = 0;
    wire ov; wire signed [15:0] r0, i0, r1, i1, r2, i2, r3, i3;
    bell_state_emulator_pipe #(.PIPE_STAGES(2)) dut (.clk(clk), .rst(rst), .start(start), .sel(sel),
        .out_valid(ov), .amp0_re(r0), .amp0_im(i0), .amp1_re(r1), .amp1_im(i1),
        .amp2_re(r2), .amp2_im(i2), .amp3_re(r3), .amp3_im(i3));
    integer pass = 0, fail = 0, n = 0, k;
    reg signed [15:0] e [0:3][0:3];   // e[sel][state]
    always @(posedge clk) if (!rst && ov) begin
        if (r0 == e[n][0] && r1 == e[n][1] && r2 == e[n][2] && r3 == e[n][3] &&
            i0 == 0 && i1 == 0 && i2 == 0 && i3 == 0) pass = pass + 1;
        else begin fail = fail + 1; $display("FAIL sel=%0d: %0d %0d %0d %0d", n, r0, r1, r2, r3); end
        $display("  Bell sel=%0d : |00>=%6d |01>=%6d |10>=%6d |11>=%6d", n, r0, r1, r2, r3);
        n = n + 1;
    end
    initial begin
        // |Phi+>, |Phi->, |Psi+>, -|Psi-> (global phase -1 from H|1>)
        e[0][0]=11585; e[0][1]=0;      e[0][2]=0;     e[0][3]=11585;
        e[1][0]=11585; e[1][1]=0;      e[1][2]=0;     e[1][3]=-11585;
        e[2][0]=0;     e[2][1]=11585;  e[2][2]=11585; e[2][3]=0;
        e[3][0]=0;     e[3][1]=-11585; e[3][2]=11585; e[3][3]=0;
        repeat (2) @(posedge clk); @(negedge clk) rst = 0;
        for (k = 0; k < 4; k = k + 1) begin @(negedge clk); start = 1; sel = k; end
        @(negedge clk) start = 0;
        repeat (8) @(posedge clk);
        $display("tb_bell_state_pipe: %0d PASSED, %0d FAILED", pass, fail);
        if (fail == 0 && n == 4) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
endmodule

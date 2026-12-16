`timescale 1ns / 1ps
// tb_ghz_state_pipe.v - GHZ+ / GHZ- for N=3 (baseline size) and N=5
module tb_ghz_state_pipe;
    reg clk = 0, rst = 1; always #5 clk = ~clk;
    reg start = 0, phase = 0;
    wire v3, v5; wire [8*16-1:0] re3, im3; wire [32*16-1:0] re5, im5;
    ghz_state_emulator_pipe #(.N_QUBITS(3)) G3 (.clk(clk), .rst(rst), .start(start), .phase(phase),
        .out_valid(v3), .amp_re(re3), .amp_im(im3));
    ghz_state_emulator_pipe #(.N_QUBITS(5)) G5 (.clk(clk), .rst(rst), .start(start), .phase(phase),
        .out_valid(v5), .amp_re(re5), .amp_im(im5));
    integer pass = 0, fail = 0, n = 0, k, ok;
    reg ph_q [0:1];
    always @(posedge clk) if (!rst && v3) begin
        ok = 1;
        for (k = 0; k < 8; k = k + 1)
            if ($signed(re3[k*16 +: 16]) != ((k == 0) ? 11585 : (k == 7) ? (ph_q[n] ? -11585 : 11585) : 0) ||
                im3[k*16 +: 16] != 0) ok = 0;
        for (k = 0; k < 32; k = k + 1)
            if ($signed(re5[k*16 +: 16]) != ((k == 0) ? 11585 : (k == 31) ? (ph_q[n] ? -11585 : 11585) : 0) ||
                im5[k*16 +: 16] != 0) ok = 0;
        if (ok) pass = pass + 1; else begin fail = fail + 1; $display("FAIL phase %0d", ph_q[n]); end
        $display("  GHZ phase=%0d: N=3 |000>=%0d |111>=%0d   N=5 |00000>=%0d |11111>=%0d", ph_q[n],
                 $signed(re3[15:0]), $signed(re3[7*16 +: 16]), $signed(re5[15:0]), $signed(re5[31*16 +: 16]));
        n = n + 1;
    end
    initial begin
        ph_q[0] = 0; ph_q[1] = 1;
        repeat (2) @(posedge clk); @(negedge clk) rst = 0;
        @(negedge clk) begin start = 1; phase = 0; end
        @(negedge clk) begin start = 1; phase = 1; end
        @(negedge clk) start = 0;
        repeat (8) @(posedge clk);
        $display("tb_ghz_state_pipe: %0d PASSED, %0d FAILED", pass, fail);
        if (fail == 0 && n == 2) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
endmodule

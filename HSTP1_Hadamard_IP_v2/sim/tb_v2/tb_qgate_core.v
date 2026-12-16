`timescale 1ns / 1ps
// ============================================================================
// tb_qgate_core.v - bit-exact, self-checking verification of qgate_core
//  * vectors from python/tools/gen_qgate_vectors.py (golden model)
//  * phase 1: full-rate streaming  -> checks latency + 1 beat/cycle throughput
//  * phase 2: random in_valid gaps and random out_ready back-pressure
//  * in-order scoreboard via TAG; every output compared bit-for-bit
// Override parameters to test other configurations (see scripts/run_iverilog.sh)
// ============================================================================
module tb_qgate_core;
    parameter WIDTH       = 16;
    parameter FRAC_BITS   = 14;
    parameter PIPE_STAGES = 3;
    parameter ROUND_MODE  = 0;
    parameter SATURATE    = 1;
    parameter NVEC        = 4000;
    parameter VEC_FILE    = "qgate_w16_r0_s1.hex";

    localparam W  = WIDTH;
    localparam VW = 16*W + 5;
    localparam TW = 16;

    reg clk = 0, rst = 1;
    always #5 clk = ~clk;

    reg  [VW-1:0] vec [0:NVEC-1];
    reg            in_valid = 0;
    wire           in_ready;
    reg  [3:0]     in_op;
    reg  [TW-1:0]  in_tag;
    reg  signed [W-1:0] a_re, a_im, b_re, b_im;
    reg  [8*W-1:0] u_coef;
    wire           out_valid;
    reg            out_ready = 1;
    wire [3:0]     out_op;
    wire [TW-1:0]  out_tag;
    wire signed [W-1:0] oar, oai, obr, obi;
    wire           out_ovf;

    qgate_core #(.WIDTH(W), .FRAC_BITS(FRAC_BITS), .PIPE_STAGES(PIPE_STAGES),
                 .ROUND_MODE(ROUND_MODE), .SATURATE(SATURATE),
                 .ENABLE_GENERIC_U(1), .TAG_W(TW)) dut (
        .clk(clk), .rst(rst),
        .in_valid(in_valid), .in_ready(in_ready), .in_op(in_op), .in_tag(in_tag),
        .a_re(a_re), .a_im(a_im), .b_re(b_re), .b_im(b_im), .u_coef(u_coef),
        .out_valid(out_valid), .out_ready(out_ready), .out_op(out_op), .out_tag(out_tag),
        .out_a_re(oar), .out_a_im(oai), .out_b_re(obr), .out_b_im(obi), .out_ovf(out_ovf));

    integer pass = 0, fail = 0, nexp = 0, i, phase_n, cyc, t_first, t_last;
    integer seed = 7;

    task drive(input integer k);
        begin
            a_re   = vec[k][0*W +: W];  a_im = vec[k][1*W +: W];
            b_re   = vec[k][2*W +: W];  b_im = vec[k][3*W +: W];
            u_coef = vec[k][4*W +: 8*W];
            in_op  = vec[k][16*W+1 +: 4];
            in_tag = k;
        end
    endtask

    // ---------------------------------------------------------- scoreboard
    always @(posedge clk) begin
        cyc = cyc + 1;
        if (!rst && out_valid && out_ready) begin
            if (out_tag !== nexp[TW-1:0]) begin
                fail = fail + 1;
                $display("FAIL order: got tag %0d expected %0d", out_tag, nexp);
            end else if (oar === vec[nexp][12*W +: W] && oai === vec[nexp][13*W +: W] &&
                         obr === vec[nexp][14*W +: W] && obi === vec[nexp][15*W +: W] &&
                         out_ovf === vec[nexp][16*W] && out_op === vec[nexp][16*W+1 +: 4]) begin
                pass = pass + 1;
            end else begin
                fail = fail + 1;
                if (fail < 10)
                    $display("FAIL vec %0d op %0d: got (%0d,%0d)(%0d,%0d) ovf=%b exp (%0d,%0d)(%0d,%0d) ovf=%b",
                        nexp, out_op, oar, oai, obr, obi, out_ovf,
                        $signed(vec[nexp][12*W +: W]), $signed(vec[nexp][13*W +: W]),
                        $signed(vec[nexp][14*W +: W]), $signed(vec[nexp][15*W +: W]), vec[nexp][16*W]);
            end
            if (nexp == 0) t_first = cyc;
            t_last = cyc;
            nexp = nexp + 1;
        end
    end

    initial begin
        cyc = 0;
        $readmemh(VEC_FILE, vec);
        a_re = 0; a_im = 0; b_re = 0; b_im = 0; u_coef = 0; in_op = 0; in_tag = 0;
        repeat (3) @(posedge clk);
        #1 rst = 0;

        // -------- phase 1: full rate, first half of the vectors -------------
        phase_n = NVEC / 2;
        i = 0;
        @(negedge clk);
        while (i < phase_n) begin
            drive(i); in_valid = 1;
            @(posedge clk);
            if (in_ready) i = i + 1;   // sampled before NBA update
            @(negedge clk);
        end
        in_valid = 0;
        while (nexp < phase_n) @(posedge clk);
        $display("phase1: %0d results delivered in %0d consecutive cycles (%s)",
                 phase_n, t_last - t_first + 1,
                 (t_last - t_first + 1 == phase_n) ? "1 beat/cycle" : "STALLED");
        if (t_last - t_first + 1 != phase_n) fail = fail + 1;

        // -------- phase 2: random valid gaps + back-pressure ---------------
        while (i < NVEC) begin
            @(negedge clk);
            out_ready = ($random(seed) % 4) != 0;
            if ($random(seed) % 3 != 0) begin
                drive(i); in_valid = 1;
            end else in_valid = 0;
            @(posedge clk);
            if (in_valid && in_ready) i = i + 1;
        end
        @(negedge clk) in_valid = 0;
        while (nexp < NVEC) begin
            @(negedge clk) out_ready = ($random(seed) % 2);
        end
        out_ready = 1;
        repeat (5) @(posedge clk);

        $display("tb_qgate_core W=%0d F=%0d PIPE=%0d ROUND=%0d SAT=%0d : %0d PASSED, %0d FAILED",
                 WIDTH, FRAC_BITS, PIPE_STAGES, ROUND_MODE, SATURATE, pass, fail);
        if (fail == 0 && pass == NVEC) $display("RESULT: PASS");
        else                            $display("RESULT: FAIL");
        $finish;
    end
endmodule

`timescale 1ns / 1ps
// ============================================================================
// tb_hadamard_core.v - bit-exact regression of hadamard_core against the
// Python golden model (python/tools/gen_hadamard_vectors.py core ...).
// Random valid/ready stalls on both sides, all 8 operations, LANES >= 1,
// checks data, overflow flag, op/user/last sideband and ordering.
// ============================================================================
module tb_hadamard_core;
    parameter WIDTH       = 16;
    parameter FRAC_BITS   = 14;
    parameter ROUND_MODE  = 1;
    parameter SATURATE    = 1;
    parameter PIPE_STAGES = 3;
    parameter LANES       = 1;
    parameter MULT_STYLE  = 0;
    parameter VEC_FILE    = "had_w16_r1_s1.hex";
    localparam W = WIDTH, L = LANES, MAXV = 4001;

    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg  [319:0] vec [0:MAXV-1];
    integer nvec, nbeats;

    reg              in_valid = 0, out_ready = 0, in_last = 0;
    reg  [2:0]       in_op = 0;
    reg  [7:0]       in_user = 0;
    reg  [L*W-1:0]   ar = 0, ai = 0, br = 0, bi = 0;
    wire             in_ready, out_valid, out_last;
    wire [2:0]       out_op;
    wire [7:0]       out_user;
    wire [L*W-1:0]   oar, oai, obr, obi;
    wire [L-1:0]     oovf;

    hadamard_core #(.WIDTH(W), .FRAC_BITS(FRAC_BITS), .LANES(L), .PIPE_STAGES(PIPE_STAGES),
        .ROUND_MODE(ROUND_MODE), .SATURATE(SATURATE), .MULT_STYLE(MULT_STYLE), .USER_W(8)) dut (
        .clk(clk), .rst_n(rst_n), .in_valid(in_valid), .in_ready(in_ready), .in_op(in_op),
        .in_user(in_user), .in_last(in_last), .a_re(ar), .a_im(ai), .b_re(br), .b_im(bi),
        .out_valid(out_valid), .out_ready(out_ready), .out_op(out_op), .out_user(out_user),
        .out_last(out_last), .out_a_re(oar), .out_a_im(oai), .out_b_re(obr), .out_b_im(obi),
        .out_ovf(oovf));

    // vector index of lane l in beat b (all lanes of a beat share the opcode)
    function integer vidx(input integer b, input integer l);
        vidx = (b / 8) * 8 * L + (b % 8) + 8 * l;
    endfunction
    function [31:0] slot(input integer v, input integer s);
        slot = vec[v][319 - 32*s -: 32];
    endfunction
    function [W-1:0] ws(input integer v, input integer s);   // W-bit field
        ws = vec[v][319 - 32*s -: 32];
    endfunction

    integer sent = 0, rcv = 0, errors = 0, checks = 0, l, v, cyc = 0, seed = 1;
    reg [31:0] e;

    task load_beat(input integer b);
        begin
            for (l = 0; l < L; l = l + 1) begin
                v = vidx(b, l);
                ar[l*W +: W] = slot(v, 1); ai[l*W +: W] = slot(v, 2);
                br[l*W +: W] = slot(v, 3); bi[l*W +: W] = slot(v, 4);
            end
            in_op   = slot(vidx(b, 0), 0);
            in_user = b[7:0];
            in_last = (b % 5) == 4;
        end
    endtask

    // driver
    always @(posedge clk) if (rst_n) begin
        if (in_valid && in_ready) sent = sent + 1;
        if (!in_valid || in_ready) begin
            if (sent < nbeats && ($random(seed) & 3) != 0) begin
                load_beat(sent); in_valid <= 1'b1;
            end else
                in_valid <= 1'b0;
        end
    end
    // sink + checker
    always @(posedge clk) if (rst_n) begin
        if (out_valid && out_ready) begin
            for (l = 0; l < L; l = l + 1) begin
                v = vidx(rcv, l);
                checks = checks + 1;
                if (oar[l*W +: W] !== ws(v, 5) || oai[l*W +: W] !== ws(v, 6) ||
                    obr[l*W +: W] !== ws(v, 7) || obi[l*W +: W] !== ws(v, 8) ||
                    oovf[l] !== vec[v][0]) begin
                    errors = errors + 1;
                    if (errors < 10)
                        $display("MISMATCH beat %0d lane %0d op %0d: got %h %h %h %h ovf %b  exp %h %h %h %h ovf %0d",
                            rcv, l, slot(v, 0), oar[l*W +: W], oai[l*W +: W], obr[l*W +: W], obi[l*W +: W],
                            oovf[l], slot(v, 5), slot(v, 6), slot(v, 7), slot(v, 8), slot(v, 9));
                end
            end
            if (out_user !== rcv[7:0] || out_op !== slot(vidx(rcv, 0), 0) || out_last !== ((rcv % 5) == 4)) begin
                errors = errors + 1;
                if (errors < 10) $display("SIDEBAND mismatch at beat %0d", rcv);
            end
            rcv = rcv + 1;
        end
        out_ready <= ($random(seed) % 4) != 0;
    end

    initial begin
        $readmemh(VEC_FILE, vec);
        nvec = 0;
        while (nvec < MAXV && vec[nvec][319:288] !== 32'hFFFFFFFF) nvec = nvec + 1;
        nbeats = nvec / L;
        repeat (4) @(posedge clk);
        rst_n = 1;
        while (rcv < nbeats && cyc < 50 * nbeats + 1000) begin @(posedge clk); cyc = cyc + 1; end
        $display("tb_hadamard_core W=%0d F=%0d RM=%0d SAT=%0d PIPE=%0d LANES=%0d MULT=%0d: %0d butterflies, %0d beats in %0d cycles, %0d errors",
                 W, FRAC_BITS, ROUND_MODE, SATURATE, PIPE_STAGES, L, MULT_STYLE, checks, rcv, cyc, errors);
        if (errors == 0 && rcv == nbeats && nbeats > 0) $display("RESULT: PASS");
        else $display("RESULT: FAIL");
        $finish;
    end
endmodule

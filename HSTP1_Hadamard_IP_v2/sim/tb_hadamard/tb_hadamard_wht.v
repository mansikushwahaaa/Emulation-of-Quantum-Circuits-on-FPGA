`timescale 1ns / 1ps
// ============================================================================
// tb_hadamard_wht.v - bit-exact regression of the Hadamard transform engine
// (hadamard_wht, W=16 F=14, MAX_QUBITS = 5 or 8) against the Python golden model:
// basis states and random normalised states, n = 1..5 qubits, random qubit
// masks, all four normalisation modes, saturation case. Checks every output
// amplitude, m_index, m_last, the overflow flag, the exact compute-cycle
// count, the done pulse and the transform counter. Random stalls on s_valid
// and m_ready.
// ============================================================================
module tb_hadamard_wht;
    parameter PIPE_STAGES = 3;
    parameter ROUND_MODE  = 1;
    parameter VEC_FILE    = "wht_p3_r1.hex";
    parameter MAX_QUBITS  = 5;
    localparam W = 16, NQ = MAX_QUBITS, MAXW = 8192;

    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg [63:0] mem [0:MAXW-1];
    reg [3:0]  cfg_nq = 1;
    reg [NQ-1:0] cfg_mask = 0;
    reg [1:0]  cfg_norm = 0;
    reg        s_valid = 0, m_ready = 0;
    reg [W-1:0] s_re = 0, s_im = 0;
    wire       s_ready, m_valid, m_last, busy, done, ovf;
    wire [W-1:0] m_re, m_im;
    wire [NQ-1:0] m_index;
    wire [31:0] cycles, ntr;

    hadamard_wht #(.WIDTH(W), .FRAC_BITS(14), .MAX_QUBITS(NQ), .PIPE_STAGES(PIPE_STAGES),
        .ROUND_MODE(ROUND_MODE), .SATURATE(1)) dut (
        .clk(clk), .rst_n(rst_n), .cfg_nq(cfg_nq), .cfg_mask(cfg_mask), .cfg_norm(cfg_norm),
        .s_valid(s_valid), .s_ready(s_ready), .s_re(s_re), .s_im(s_im),
        .m_valid(m_valid), .m_ready(m_ready), .m_re(m_re), .m_im(m_im),
        .m_last(m_last), .m_index(m_index),
        .busy(busy), .done(done), .ovf(ovf), .cycles(cycles), .n_transforms(ntr));

    integer p = 0, t = 0, n, i, errors = 0, checks = 0, tests = 0, seed = 5, base, ndone = 0;
    reg [7:0] exp_ovf;
    reg [15:0] exp_cyc;

    always @(posedge clk) if (done) ndone = ndone + 1;

    initial begin
        $readmemh(VEC_FILE, mem);
        repeat (3) @(posedge clk);
        rst_n <= 1;
        @(posedge clk);
        while (mem[p][63:56] == 8'hA5) begin
            cfg_nq   <= mem[p][55:48];
            cfg_mask <= mem[p][47:32];
            cfg_norm <= mem[p][31:24];
            exp_ovf  = mem[p][23:16];
            exp_cyc  = mem[p][15:0];
            n = 1 << mem[p][55:48];
            base = p + 1;
            // ---- stream the input vector with random gaps
            i = 0;
            while (i < n) begin
                @(negedge clk);
                if (($random(seed) & 3) != 0) begin
                    s_valid = 1; s_re = mem[base + i][15:0]; s_im = mem[base + i][31:16];
                    @(posedge clk);
                    if (s_ready) i = i + 1;
                    #1 s_valid = 0;
                end
            end
            // ---- collect the output with random back-pressure
            i = 0;
            while (i < n) begin
                @(negedge clk);
                m_ready = ($random(seed) & 1);
                @(posedge clk);
                if (m_valid && m_ready) begin
                    checks = checks + 1;
                    if (m_re !== mem[base + n + i][15:0] || m_im !== mem[base + n + i][31:16] ||
                        m_index !== i[NQ-1:0] || m_last !== (i == n - 1)) begin
                        errors = errors + 1;
                        if (errors < 10) $display("MISMATCH test %0d idx %0d: got %h %h exp %h %h",
                            tests, i, m_re, m_im, mem[base + n + i][15:0], mem[base + n + i][31:16]);
                    end
                    i = i + 1;
                end
            end
            #1 m_ready = 0;
            @(posedge clk); @(posedge clk);
            if (ovf !== exp_ovf[0] || cycles[15:0] !== exp_cyc) begin
                errors = errors + 1;
                $display("STATUS mismatch test %0d (nq %0d mask %h norm %0d): ovf %b/%0d cycles %0d/%0d",
                         tests, mem[p][55:48], mem[p][47:32], mem[p][31:24], ovf, exp_ovf, cycles, exp_cyc);
            end
            tests = tests + 1;
            p = base + 2 * n;
        end
        if (ndone != tests || ntr != tests) begin
            errors = errors + 1; $display("done pulses %0d / transforms %0d / tests %0d", ndone, ntr, tests);
        end
        $display("tb_hadamard_wht PIPE=%0d RM=%0d: %0d transforms, %0d amplitudes checked, %0d errors",
                 PIPE_STAGES, ROUND_MODE, tests, checks, errors);
        if (errors == 0 && tests > 0) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
endmodule

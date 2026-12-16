`timescale 1ns / 1ps
// ============================================================================
// tb_qsv_engine.v - system-level verification of qsv_engine + qsv_sampler
// For each program of sim/vectors/engine_progs.hex (benchmarks + random
// circuits compiled from Qiskit by python/tools/gen_engine_tests.py):
//   * run the engine, compare all 2^N amplitudes BIT-EXACTLY with the golden
//     model, plus gate count, overflow flag and the exact cycle count
//   * run 1000 hardware shots, compare the histogram bit-exactly
// Finally an illegal instruction (target >= N) must raise error.
// ============================================================================
module tb_qsv_engine;
    parameter NPROG = 16, SLOT = 256, SHOTS = 1000, N = 4, W = 16, PIPE = 3;
    localparam DIM = 1 << N;
    localparam PER = 1 + 2 * DIM;

    reg clk = 0, rst = 1; always #5 clk = ~clk;
    reg  [31:0] mem [0:NPROG*SLOT-1];
    reg  [63:0] expv [0:NPROG*PER-1];
    reg  [31:0] base = 0;
    reg  [31:0] bad_prog [0:3];
    reg         use_bad = 0;
    reg  [31:0] instr;
    wire [7:0]  iaddr;
    reg  start = 0, sstart = 0;
    wire busy, done, err, ovf, sbusy, sdone, svalid;
    wire [31:0] cycles; wire [15:0] gates; wire [7:0] pc;
    wire [DIM*W-1:0] sre, sim;
    reg  [N-1:0] haddr = 0; wire [15:0] hcount; wire [N-1:0] smp;

    // 1-cycle synchronous program memory (like BRAM / qprog_rom)
    always @(posedge clk) instr <= use_bad ? bad_prog[iaddr[1:0]] : mem[base + iaddr];

    qsv_engine #(.N_QUBITS(N), .WIDTH(W), .FRAC_BITS(W-2), .PIPE_STAGES(PIPE)) dut (
        .clk(clk), .rst(rst), .start(start), .busy(busy), .done(done), .error(err),
        .instr_addr(iaddr), .instr_data(instr), .rd_addr({N{1'b0}}), .rd_re(), .rd_im(),
        .state_re_flat(sre), .state_im_flat(sim), .ovf_sticky(ovf),
        .cycle_count(cycles), .gate_count(gates), .pc_out(pc));
    qsv_sampler #(.N_QUBITS(N), .WIDTH(W), .FRAC_BITS(W-2)) smpl (
        .clk(clk), .rst(rst), .start(sstart), .n_shots(SHOTS[15:0]),
        .state_re_flat(sre), .state_im_flat(sim), .busy(sbusy), .done(sdone),
        .hist_addr(haddr), .hist_count(hcount), .sample_valid(svalid), .sample(smp));

    integer pass = 0, fail = 0, p, k, e, bad, total_cycles = 0;
    initial begin
        $readmemh("engine_progs.hex", mem);
        $readmemh("engine_expect.hex", expv);
        bad_prog[0] = 32'h1000_0000; bad_prog[1] = 32'h0000_0094;  // H on q9: illegal
        bad_prog[2] = 32'h2000_0000; bad_prog[3] = 32'h2000_0000;
        repeat (3) @(posedge clk); @(negedge clk) rst = 0;
        for (p = 0; p < NPROG; p = p + 1) begin
            base = p * SLOT;
            @(negedge clk) start = 1; @(negedge clk) start = 0;
            while (!done) @(negedge clk);
            e = p * PER; bad = 0;
            if (cycles !== expv[e][31:0] || gates !== expv[e][47:32] || ovf !== expv[e][48] || err) begin
                bad = 1;
                $display("  meta mismatch: cycles %0d/%0d gates %0d/%0d ovf %b/%b", cycles, expv[e][31:0],
                         gates, expv[e][47:32], ovf, expv[e][48]);
            end
            for (k = 0; k < DIM; k = k + 1)
                if (sre[k*W +: W] !== expv[e+1+k][15:0] || sim[k*W +: W] !== expv[e+1+k][31:16]) begin
                    bad = 1;
                    $display("  state %0d: got (%0d,%0d) exp (%0d,%0d)", k, $signed(sre[k*W +: W]),
                             $signed(sim[k*W +: W]), $signed(expv[e+1+k][15:0]), $signed(expv[e+1+k][31:16]));
                end
            // hardware shots
            @(negedge clk) sstart = 1; @(negedge clk) sstart = 0;
            while (!sdone) @(negedge clk);
            for (k = 0; k < DIM; k = k + 1) begin
                haddr = k; #1;
                if (hcount !== expv[e+1+DIM+k][15:0]) begin
                    bad = 1; $display("  hist %0d: got %0d exp %0d", k, hcount, expv[e+1+DIM+k][15:0]);
                end
            end
            total_cycles = total_cycles + cycles;
            if (bad) fail = fail + 1; else pass = pass + 1;
            $display("program %2d: %0s  gates=%0d cycles=%0d  P(|0>)..: %0d %0d %0d %0d ...", p,
                     bad ? "FAIL" : "PASS", gates, cycles, dut.sre[0], dut.sre[1], dut.sre[2], dut.sre[3]);
        end
        // illegal instruction -> error flag
        use_bad = 1;
        @(negedge clk) start = 1; @(negedge clk) start = 0;
        while (!done) @(negedge clk);
        if (err) pass = pass + 1; else begin fail = fail + 1; $display("FAIL: illegal gate not flagged"); end
        $display("tb_qsv_engine: %0d programs + illegal-op test: %0d PASSED, %0d FAILED (%0d engine cycles)",
                 NPROG, pass, fail, total_cycles);
        if (fail == 0) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
endmodule

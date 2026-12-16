// top_level_integration_tb_fixed.v - baseline integration testbench with the
// check-label vector widened from 256 to 384 bits (the original truncated
// 'Teleportation correction logic correct' to 'rtation correction logic correct').
`timescale 1ns / 1ps
// top_level_integration_tb.v
module top_level_integration_tb_fixed;
 
    // ---------- 1. Full Adder ----------
    reg fa_A, fa_B, fa_Cin;
    wire fa_Sum, fa_Cout;
    quantum_full_adder FA (.A(fa_A), .B(fa_B), .Cin(fa_Cin), .Sum(fa_Sum), .Cout(fa_Cout));
 
    // ---------- 2. Bell State ----------
    wire signed [15:0] bs_amp0_re, bs_amp0_im, bs_amp1_re, bs_amp1_im;
    wire signed [15:0] bs_amp2_re, bs_amp2_im, bs_amp3_re, bs_amp3_im;
    bell_state_emulator BS (
        .amp0_re(bs_amp0_re), .amp0_im(bs_amp0_im),
        .amp1_re(bs_amp1_re), .amp1_im(bs_amp1_im),
        .amp2_re(bs_amp2_re), .amp2_im(bs_amp2_im),
        .amp3_re(bs_amp3_re), .amp3_im(bs_amp3_im)
    );
 
    // ---------- 3. GHZ State ----------
    wire signed [15:0] g0, g1, g2, g3, g4, g5, g6, g7;
    ghz_state_emulator GHZ (
        .amp0_re(g0), .amp1_re(g1), .amp2_re(g2), .amp3_re(g3),
        .amp4_re(g4), .amp5_re(g5), .amp6_re(g6), .amp7_re(g7)
    );
 
    // ---------- 4. Probability Calculator (fed from Bell state amp0) ----------
    wire signed [15:0] prob_out;
    probability_calculator PROB (.amp_re(bs_amp0_re), .amp_im(bs_amp0_im), .probability(prob_out));
 
    // ---------- 5. Configurable Hadamard (16-bit config, matches Bell state gate) ----------
    wire signed [15:0] had_out_a_re, had_out_a_im, had_out_b_re, had_out_b_im;
    hadamard_stage_configurable #(16, 14, 16'sd11585) HAD (
        .a_re(16'sd16384), .a_im(16'sd0), .b_re(16'sd0), .b_im(16'sd0),
        .out_a_re(had_out_a_re), .out_a_im(had_out_a_im),
        .out_b_re(had_out_b_re), .out_b_im(had_out_b_im)
    );
 
    // ---------- 6. Teleportation Correction FSM ----------
    reg tp_clk, tp_rst, tp_meas_valid, tp_meas_q0, tp_meas_q1;
    wire tp_apply_x, tp_apply_z, tp_done;
    teleport_correction_fsm TFSM (
        .clk(tp_clk), .rst(tp_rst), .meas_valid(tp_meas_valid),
        .meas_q0(tp_meas_q0), .meas_q1(tp_meas_q1),
        .apply_x(tp_apply_x), .apply_z(tp_apply_z), .done(tp_done)
    );
    initial tp_clk = 0;
    always #5 tp_clk = ~tp_clk;
 
    integer pass_count, fail_count;
 
    task check(input cond, input [8*48-1:0] label);
        begin
            if (cond) begin
                pass_count = pass_count + 1;
                $display("  PASS - %s", label);
            end else begin
                fail_count = fail_count + 1;
                $display("  FAIL - %s", label);
            end
        end
    endtask
 
    initial begin
        pass_count = 0;
        fail_count = 0;
        $display("=====================================================");
        $display("STAGE 7 FINAL INTEGRATION DEMO");
        $display("=====================================================");
 
        fa_A = 1; fa_B = 1; fa_Cin = 0; #10;
        $display("\n[1] Full Adder: A=%b B=%b Cin=%b -> Sum=%b Cout=%b", fa_A, fa_B, fa_Cin, fa_Sum, fa_Cout);
        check((fa_Sum == 0 && fa_Cout == 1), "Full Adder result correct");
 
        #10;
        $display("\n[2] Bell State: amp00=%d amp11=%d (expect both 11585)", bs_amp0_re, bs_amp3_re);
        check((bs_amp0_re == 11585 && bs_amp3_re == 11585 && bs_amp1_re == 0 && bs_amp2_re == 0),
              "Bell state amplitudes correct");
 
        $display("\n[3] GHZ State: amp000=%d amp111=%d (expect both 11585)", g0, g7);
        check((g0 == 11585 && g7 == 11585 && g1==0 && g2==0 && g3==0 && g4==0 && g5==0 && g6==0),
              "GHZ state amplitudes correct");
 
        $display("\n[4] Probability of |00>: %d (expect ~8192, meaning 0.5)", prob_out);
        check((prob_out == 8191 || prob_out == 8192), "Probability calculation correct");
 
        $display("\n[5] Configurable Hadamard (16-bit): out_a_re=%d (expect 11585)", had_out_a_re);
        check((had_out_a_re == 11585), "Configurable Hadamard matches Bell state gate");
 
        tp_rst = 1; tp_meas_valid = 0; @(posedge tp_clk); tp_rst = 0;
        tp_meas_q0 = 1; tp_meas_q1 = 0; tp_meas_valid = 1;
        @(posedge tp_clk); tp_meas_valid = 0;
        @(posedge tp_clk); @(posedge tp_clk);
        $display("\n[6] Teleport FSM: meas_q0=1 meas_q1=0 -> apply_x=%b apply_z=%b (expect apply_x=0 apply_z=1)",
                  tp_apply_x, tp_apply_z);
        check((tp_apply_x == 0 && tp_apply_z == 1), "Teleportation correction logic correct");
 
        $display("\n=====================================================");
        $display("RESULT: %0d PASSED, %0d FAILED", pass_count, fail_count);
        if (fail_count == 0)
            $display("ALL STAGES VERIFIED TOGETHER -- PROJECT FUNCTIONALLY COMPLETE");
        if (fail_count == 0) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $display("=====================================================");
        $finish;
    end
endmodule
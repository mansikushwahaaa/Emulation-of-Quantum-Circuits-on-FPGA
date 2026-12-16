`timescale 1ns / 1ps
// ============================================================================
// tb_teleport_fsm_fixed.v - corrected testbench for the UNCHANGED baseline
// teleport_correction_fsm. Fixes two issues of tb_teleport_fsm.v:
//   1. stimulus is now driven on the falling edge (no race with posedge)
//   2. it waits one more edge so the one-cycle 'done' pulse is observed
//      before the next case resets the FSM (report Table 5.9 "not tested")
// ============================================================================
module tb_teleport_fsm_fixed;
    reg clk = 0, rst = 1, meas_valid = 0, meas_q0 = 0, meas_q1 = 0;
    wire apply_x, apply_z, done;
    teleport_correction_fsm UUT (.clk(clk), .rst(rst), .meas_valid(meas_valid), .meas_q0(meas_q0),
        .meas_q1(meas_q1), .apply_x(apply_x), .apply_z(apply_z), .done(done));
    always #5 clk = ~clk;
    integer pass = 0, fail = 0, k, seen_done;
    task run_case(input q0, input q1);
        begin
            @(negedge clk); rst = 1; @(negedge clk); rst = 0;
            meas_q0 = q0; meas_q1 = q1; meas_valid = 1;
            @(negedge clk); meas_valid = 0;            // edge 1: IDLE -> LATCH
            @(negedge clk); @(negedge clk);            // edges 2,3: CORRECT sets outputs
            if (apply_x == q1 && apply_z == q0) pass = pass + 1; else fail = fail + 1;
            seen_done = 0;
            @(negedge clk); if (done) seen_done = 1;   // edge 4: FINISHED sets done
            if (seen_done) pass = pass + 1; else fail = fail + 1;
            $display("meas_q0=%b meas_q1=%b -> apply_x=%b apply_z=%b done=%b (expect %b %b 1)",
                     q0, q1, apply_x, apply_z, seen_done[0], q1, q0);
        end
    endtask
    initial begin
        for (k = 0; k < 4; k = k + 1) run_case(k[0], k[1]);
        $display("tb_teleport_fsm_fixed: %0d PASSED, %0d FAILED", pass, fail);
        if (fail == 0) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
endmodule

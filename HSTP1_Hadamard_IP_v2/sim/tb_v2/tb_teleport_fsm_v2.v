`timescale 1ns / 1ps
// tb_teleport_fsm_v2.v - all four measurement outcomes, done/ack handshake,
// back-to-back teleports, overrun detection and Pauli-frame accumulation
module tb_teleport_fsm_v2;
    reg clk = 0, rst = 1; always #5 clk = ~clk;
    reg mv = 0, m0 = 0, m1 = 0, ack = 0, fclr = 0;
    wire ax, az, cv, done, busy, ovr, fx, fz; wire [3:0] op; wire [15:0] nt;
    teleport_correction_fsm_v2 dut (.clk(clk), .rst(rst), .meas_valid(mv), .meas_q0(m0), .meas_q1(m1),
        .done_ack(ack), .frame_clr(fclr), .apply_x(ax), .apply_z(az), .corr_op(op), .corr_valid(cv),
        .done(done), .busy(busy), .overrun(ovr), .frame_x(fx), .frame_z(fz), .n_teleports(nt));
    integer pass = 0, fail = 0, k, cyc;
    reg efx, efz;
    task check(input c, input [8*40-1:0] msg);
        begin if (c) pass = pass + 1; else begin fail = fail + 1; $display("FAIL: %0s", msg); end end
    endtask
    task teleport(input q0, input q1);
        begin
            @(negedge clk); mv = 1; m0 = q0; m1 = q1;
            @(negedge clk); mv = 0;
            cyc = 0;
            while (!cv) begin @(negedge clk); cyc = cyc + 1; end
            check(ax == q1 && az == q0, "apply_x/apply_z rule");
            check(op == (q1 ? (q0 ? 4'd2 : 4'd1) : (q0 ? 4'd3 : 4'd0)), "corr_op opcode");
            @(negedge clk);
            check(done == 1'b1, "done asserted");
            @(negedge clk); @(negedge clk);
            check(done == 1'b1, "done held until ack");
            ack = 1; @(negedge clk); ack = 0;
            check(done == 1'b0, "done cleared by ack");
            efx = efx ^ q1; efz = efz ^ q0;
            check(fx == efx && fz == efz, "Pauli frame");
            $display("  m0=%b m1=%b -> apply_x=%b apply_z=%b corr_op=%0d done=1 frame=(%b,%b)",
                     q0, q1, ax, az, op, fx, fz);
        end
    endtask
    initial begin
        efx = 0; efz = 0;
        repeat (2) @(posedge clk); @(negedge clk) rst = 0;
        for (k = 0; k < 4; k = k + 1) teleport(k[0], k[1]);
        teleport(1, 1); teleport(0, 1);
        check(nt == 6, "teleport counter");
        check(ovr == 1'b0, "no overrun yet");
        // overrun: second measurement while busy
        @(negedge clk); mv = 1; m0 = 1; m1 = 0; @(negedge clk); mv = 1; @(negedge clk); mv = 0;
        repeat (4) @(negedge clk);
        check(ovr == 1'b1, "overrun detected");
        fclr = 1; @(negedge clk); fclr = 0;
        check(fx == 0 && fz == 0, "frame clear");
        $display("tb_teleport_fsm_v2: %0d PASSED, %0d FAILED", pass, fail);
        if (fail == 0) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
endmodule

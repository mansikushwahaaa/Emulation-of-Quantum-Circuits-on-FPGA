`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
module tb_teleport_correction_fsm;
    reg clk, rst, meas_valid, meas_q0, meas_q1;
    wire apply_x, apply_z, done;

    teleport_correction_fsm UUT(
        .clk(clk), .rst(rst), .meas_valid(meas_valid),
        .meas_q0(meas_q0), .meas_q1(meas_q1),
        .apply_x(apply_x), .apply_z(apply_z), .done(done)
    );

    // this line just makes clk flip every 5ns, forever -- that's a "clock"
    initial clk = 0;
    always #5 clk = ~clk;

    task run_case(input q0, input q1);
        begin
            rst = 1; meas_valid = 0; @(posedge clk); rst = 0;
            meas_q0 = q0; meas_q1 = q1; meas_valid = 1;
            @(posedge clk); meas_valid = 0;
            @(posedge clk); @(posedge clk);   // give the FSM time to step through
            $display("meas_q0=%b meas_q1=%b -> apply_x=%b apply_z=%b done=%b  (expect apply_x=%b apply_z=%b)",
                      q0, q1, apply_x, apply_z, done, q1, q0);
        end
    endtask

    initial begin
        run_case(0, 0);
        run_case(0, 1);
        run_case(1, 0);
        run_case(1, 1);
        $finish;
    end
endmodule
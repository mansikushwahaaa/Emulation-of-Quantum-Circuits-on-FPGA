`timescale 1ns / 1ps

module teleport_correction_fsm(
    input  clk,
    input  rst,
    input  meas_valid,     // pulses high for 1 clock when a measurement is ready
    input  meas_q0,        // the measured value of qubit 0 (0 or 1)
    input  meas_q1,        // the measured value of qubit 1 (0 or 1)
    output reg apply_x,    // tells the system "fire an X correction"
    output reg apply_z,    // tells the system "fire a Z correction"
    output reg done
);
    localparam IDLE = 2'b00, LATCH = 2'b01, CORRECT = 2'b10, FINISHED = 2'b11;
    reg [1:0] state;
    reg latched_q0, latched_q1;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state   <= IDLE;
            apply_x <= 0;
            apply_z <= 0;
            done    <= 0;
        end else begin
            case (state)
                IDLE: begin
                    done <= 0;
                    if (meas_valid) begin
                        latched_q0 <= meas_q0;
                        latched_q1 <= meas_q1;
                        state <= LATCH;
                    end
                end
                LATCH: begin
                    state <= CORRECT;
                end
                CORRECT: begin
                    apply_x <= latched_q1;   // teleportation rule: bit1 -> X
                    apply_z <= latched_q0;   // teleportation rule: bit0 -> Z
                    state   <= FINISHED;
                end
                FINISHED: begin
                    done  <= 1;
                    state <= IDLE;
                end
            endcase
        end
    end
endmodule

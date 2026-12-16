`timescale 1ns / 1ps
// ============================================================================
// teleport_correction_fsm_v2.v  -  Stage 6 enhanced: classical feed-forward
// Same IDLE -> LATCH -> CORRECT -> FINISHED machine and the same rule
// (apply_x = m1, apply_z = m0) as the baseline, plus:
//   * done is HELD until done_ack or the next measurement (baseline done was
//     only one cycle wide and was never observed by its testbench)
//   * corr_valid one-cycle strobe when apply_x / apply_z are updated
//   * corr_op : correction as a qgate_core opcode (I, X, Z, or Y for X+Z;
//     Z*X = iY differs only by a global phase) -> drives the gate IP directly
//   * busy flag, overrun error when meas_valid arrives while busy
//   * Pauli-frame tracking: frame_x / frame_z accumulate corrections over a
//     chain of teleportations / entanglement swaps (cleared by frame_clr)
//   * synchronous reset (Xilinx-recommended), one-hot friendly encoding
// ============================================================================
module teleport_correction_fsm_v2 (
    input  wire       clk,
    input  wire       rst,
    input  wire       meas_valid,
    input  wire       meas_q0,     // m0 -> Z correction
    input  wire       meas_q1,     // m1 -> X correction
    input  wire       done_ack,
    input  wire       frame_clr,
    output reg        apply_x,
    output reg        apply_z,
    output reg  [3:0] corr_op,
    output reg        corr_valid,
    output reg        done,
    output wire       busy,
    output reg        overrun,
    output reg        frame_x,
    output reg        frame_z,
    output reg  [15:0] n_teleports
);
    localparam IDLE = 2'b00, LATCH = 2'b01, CORRECT = 2'b10, FINISHED = 2'b11;
    localparam [3:0] OP_I = 4'd0, OP_X = 4'd1, OP_Y = 4'd2, OP_Z = 4'd3;
    reg [1:0] state;
    reg       latched_q0, latched_q1;

    assign busy = (state != IDLE);

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE; apply_x <= 0; apply_z <= 0; corr_op <= OP_I;
            corr_valid <= 0; done <= 0; overrun <= 0;
            frame_x <= 0; frame_z <= 0; n_teleports <= 0;
            latched_q0 <= 0; latched_q1 <= 0;
        end else begin
            corr_valid <= 1'b0;
            if (frame_clr) begin frame_x <= 0; frame_z <= 0; end
            if (done_ack) done <= 1'b0;
            if (meas_valid && busy) overrun <= 1'b1;
            case (state)
                IDLE: if (meas_valid) begin
                          latched_q0 <= meas_q0;
                          latched_q1 <= meas_q1;
                          done  <= 1'b0;
                          state <= LATCH;
                      end
                LATCH:   state <= CORRECT;
                CORRECT: begin
                    apply_x <= latched_q1;
                    apply_z <= latched_q0;
                    case ({latched_q1, latched_q0})
                        2'b00: corr_op <= OP_I;
                        2'b10: corr_op <= OP_X;
                        2'b01: corr_op <= OP_Z;
                        2'b11: corr_op <= OP_Y;
                    endcase
                    corr_valid <= 1'b1;
                    if (!frame_clr) begin
                        frame_x <= frame_x ^ latched_q1;
                        frame_z <= frame_z ^ latched_q0;
                    end
                    state <= FINISHED;
                end
                FINISHED: begin
                    done  <= 1'b1;
                    n_teleports <= n_teleports + 1;
                    state <= IDLE;
                end
            endcase
        end
    end
endmodule

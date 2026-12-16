`timescale 1ns / 1ps
// ============================================================================
// bell_state_pipe.v  -  Stage 2 enhanced: pipelined Bell-basis generator
// Same circuit as the baseline bell_state_emulator (H on q0, CNOT q0->q1, CNOT
// as a wire permutation) but
//   * built on the pipelined qgate_core (PIPE_STAGES, ROUND_MODE parameters)
//   * run-time input basis state |q1 q0> = sel -> all four Bell states:
//       sel=0 |Phi+>  sel=1 |Phi->  sel=2 |Psi+>  sel=3 |Psi->
//   * start/out_valid handshake, registered outputs, 1 result per clock
// Output ordering is identical to the baseline (ampK = Qiskit basis |K>).
// ============================================================================
module bell_state_emulator_pipe #(
    parameter WIDTH       = 16,
    parameter FRAC_BITS   = 14,
    parameter PIPE_STAGES = 2,
    parameter ROUND_MODE  = 0
)(
    input  wire                    clk,
    input  wire                    rst,
    input  wire                    start,
    input  wire [1:0]              sel,
    output reg                     out_valid,
    output reg  signed [WIDTH-1:0] amp0_re, amp0_im,
    output reg  signed [WIDTH-1:0] amp1_re, amp1_im,
    output reg  signed [WIDTH-1:0] amp2_re, amp2_im,
    output reg  signed [WIDTH-1:0] amp3_re, amp3_im
);
    localparam signed [WIDTH-1:0] START = (1 << FRAC_BITS);
    localparam signed [WIDTH-1:0] ZERO  = 0;
    localparam [3:0] OP_H = 4'd4;

    wire signed [WIDTH-1:0] c0a_re, c0a_im, c0b_re, c0b_im;
    wire signed [WIDTH-1:0] c1a_re, c1a_im, c1b_re, c1b_im;
    wire v0, v1;

    // H on q0: pair (|00>,|01>) and pair (|10>,|11>)
    qgate_core #(.WIDTH(WIDTH), .FRAC_BITS(FRAC_BITS), .PIPE_STAGES(PIPE_STAGES),
                 .ROUND_MODE(ROUND_MODE), .ENABLE_GENERIC_U(0), .TAG_W(1)) HAD1 (
        .clk(clk), .rst(rst), .in_valid(start), .in_ready(), .in_op(OP_H), .in_tag(1'b0),
        .a_re(sel == 2'd0 ? START : ZERO), .a_im(ZERO),
        .b_re(sel == 2'd1 ? START : ZERO), .b_im(ZERO), .u_coef({8*WIDTH{1'b0}}),
        .out_valid(v0), .out_ready(1'b1), .out_op(), .out_tag(),
        .out_a_re(c0a_re), .out_a_im(c0a_im), .out_b_re(c0b_re), .out_b_im(c0b_im), .out_ovf());
    qgate_core #(.WIDTH(WIDTH), .FRAC_BITS(FRAC_BITS), .PIPE_STAGES(PIPE_STAGES),
                 .ROUND_MODE(ROUND_MODE), .ENABLE_GENERIC_U(0), .TAG_W(1)) HAD2 (
        .clk(clk), .rst(rst), .in_valid(start), .in_ready(), .in_op(OP_H), .in_tag(1'b0),
        .a_re(sel == 2'd2 ? START : ZERO), .a_im(ZERO),
        .b_re(sel == 2'd3 ? START : ZERO), .b_im(ZERO), .u_coef({8*WIDTH{1'b0}}),
        .out_valid(v1), .out_ready(1'b1), .out_op(), .out_tag(),
        .out_a_re(c1a_re), .out_a_im(c1a_im), .out_b_re(c1b_re), .out_b_im(c1b_im), .out_ovf());

    // CNOT(q0 -> q1): swap |01> <-> |11>  (pure wiring), then output register
    always @(posedge clk) begin
        if (rst) out_valid <= 1'b0; else out_valid <= v0;
        amp0_re <= c0a_re; amp0_im <= c0a_im;
        amp1_re <= c1b_re; amp1_im <= c1b_im;
        amp2_re <= c1a_re; amp2_im <= c1a_im;
        amp3_re <= c0b_re; amp3_im <= c0b_im;
    end
endmodule

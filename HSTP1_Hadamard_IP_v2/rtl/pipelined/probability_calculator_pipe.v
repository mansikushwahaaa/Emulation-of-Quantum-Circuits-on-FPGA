`timescale 1ns / 1ps
// ============================================================================
// probability_calculator_pipe.v  -  Stage 4 enhanced: streaming Born-rule unit
//   P = Re^2 + Im^2, 3-stage pipeline (input reg | DSP squares | sum+round)
//   * ROUND_MODE 0: floor((re^2+im^2)/2^F)   1: round-half-up
//     (baseline truncated each square separately -> 8191 for the Bell
//      amplitude; ROUND_MODE=1 returns the exact 8192 = 0.5)
//   * index tag in/out, in_last marks the final amplitude of a state vector
//   * sum_prob = running sum of P over the vector (normalisation check),
//     valid together with out_last
//   * output width WIDTH+1 (unsigned), so P = 1.0 and sums >= 1 never wrap
// ============================================================================
module probability_calculator_pipe #(
    parameter WIDTH      = 16,
    parameter FRAC_BITS  = 14,
    parameter ROUND_MODE = 0,
    parameter IDX_W      = 8
)(
    input  wire                    clk,
    input  wire                    rst,
    input  wire                    in_valid,
    input  wire                    in_last,
    input  wire [IDX_W-1:0]        in_idx,
    input  wire signed [WIDTH-1:0] amp_re,
    input  wire signed [WIDTH-1:0] amp_im,
    output reg                     out_valid,
    output reg                     out_last,
    output reg  [IDX_W-1:0]        out_idx,
    output reg  [WIDTH:0]          probability,
    output reg  [WIDTH+7:0]        sum_prob
);
    // stage 1: register operands
    reg signed [WIDTH-1:0] r1, i1; reg v1, l1; reg [IDX_W-1:0] x1;
    // stage 2: squares (DSP48E1 with M register)
    reg [2*WIDTH-1:0] sq_r, sq_i; reg v2, l2; reg [IDX_W-1:0] x2;
    wire [2*WIDTH:0]  sq_sum = sq_r + sq_i;
    wire [2*WIDTH:0]  sq_rnd = (ROUND_MODE != 0) ? sq_sum + (1 << (FRAC_BITS - 1)) : sq_sum;
    wire [WIDTH:0]    p_new  = sq_rnd >> FRAC_BITS;
    reg  [WIDTH+7:0]  acc;

    always @(posedge clk) begin
        if (rst) begin
            v1 <= 0; v2 <= 0; out_valid <= 0; out_last <= 0; acc <= 0; sum_prob <= 0;
        end else begin
            v1 <= in_valid; l1 <= in_last; x1 <= in_idx; r1 <= amp_re; i1 <= amp_im;
            v2 <= v1; l2 <= l1; x2 <= x1;
            sq_r <= r1 * r1;  sq_i <= i1 * i1;
            out_valid <= v2; out_last <= v2 & l2; out_idx <= x2;
            if (v2) begin
                probability <= p_new;
                if (l2) begin sum_prob <= acc + p_new; acc <= 0; end
                else          acc <= acc + p_new;
            end
        end
    end
endmodule

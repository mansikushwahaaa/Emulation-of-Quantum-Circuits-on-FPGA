`timescale 1ns / 1ps
// ============================================================================
// ghz_state_pipe.v  -  Stage 3 enhanced: N-qubit pipelined GHZ generator
// Generalises ghz_state_emulator (3 qubits, combinational) to N_QUBITS:
//   step 1: H on q0 -> 2^(N-1) qgate_core instances (rule 2 of the report)
//   step 2: CNOT chain q0->q1->...->q(N-1) -> compile-time wire permutation
// phase = 0 gives (|0..0> + |1..1>)/sqrt2, phase = 1 gives (|0..0> - |1..1>)/sqrt2
// Outputs are flattened buses: amp_re[k*WIDTH +: WIDTH] = Re <k|psi>.
// ============================================================================
module ghz_state_emulator_pipe #(
    parameter N_QUBITS    = 3,
    parameter WIDTH       = 16,
    parameter FRAC_BITS   = 14,
    parameter PIPE_STAGES = 2,
    parameter ROUND_MODE  = 0
)(
    input  wire                              clk,
    input  wire                              rst,
    input  wire                              start,
    input  wire                              phase,
    output reg                               out_valid,
    output reg  [(1<<N_QUBITS)*WIDTH-1:0]    amp_re,
    output reg  [(1<<N_QUBITS)*WIDTH-1:0]    amp_im
);
    localparam DIM = 1 << N_QUBITS;
    localparam signed [WIDTH-1:0] START = (1 << FRAC_BITS);

    // CNOT chain applied to a basis index (compile-time permutation)
    function integer cx_chain;
        input integer k;
        integer j, v;
        begin
            v = k;
            for (j = 0; j < N_QUBITS - 1; j = j + 1)
                if ((v >> j) & 1) v = v ^ (1 << (j + 1));
            cx_chain = v;
        end
    endfunction

    wire [DIM*WIDTH-1:0] h_re, h_im;
    wire [DIM/2-1:0]     hv;

    genvar p, k;
    generate
        for (p = 0; p < DIM/2; p = p + 1) begin : g_had
            // pair (2p, 2p+1): only pair 0 carries the initial amplitude
            wire signed [WIDTH-1:0] ain = (p == 0 && phase == 1'b0) ? START : {WIDTH{1'b0}};
            wire signed [WIDTH-1:0] bin = (p == 0 && phase == 1'b1) ? START : {WIDTH{1'b0}};
            qgate_core #(.WIDTH(WIDTH), .FRAC_BITS(FRAC_BITS), .PIPE_STAGES(PIPE_STAGES),
                         .ROUND_MODE(ROUND_MODE), .ENABLE_GENERIC_U(0), .TAG_W(1)) HAD (
                .clk(clk), .rst(rst), .in_valid(start), .in_ready(), .in_op(4'd4), .in_tag(1'b0),
                .a_re(ain), .a_im({WIDTH{1'b0}}), .b_re(bin), .b_im({WIDTH{1'b0}}),
                .u_coef({8*WIDTH{1'b0}}),
                .out_valid(hv[p]), .out_ready(1'b1), .out_op(), .out_tag(),
                .out_a_re(h_re[(2*p)*WIDTH +: WIDTH]),   .out_a_im(h_im[(2*p)*WIDTH +: WIDTH]),
                .out_b_re(h_re[(2*p+1)*WIDTH +: WIDTH]), .out_b_im(h_im[(2*p+1)*WIDTH +: WIDTH]),
                .out_ovf());
        end
        for (k = 0; k < DIM; k = k + 1) begin : g_perm
            always @(posedge clk) begin
                amp_re[cx_chain(k)*WIDTH +: WIDTH] <= h_re[k*WIDTH +: WIDTH];
                amp_im[cx_chain(k)*WIDTH +: WIDTH] <= h_im[k*WIDTH +: WIDTH];
            end
        end
    endgenerate

    always @(posedge clk) begin
        if (rst) out_valid <= 1'b0; else out_valid <= hv[0];
    end
endmodule

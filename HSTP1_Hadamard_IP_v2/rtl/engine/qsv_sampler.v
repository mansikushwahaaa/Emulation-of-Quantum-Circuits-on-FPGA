`timescale 1ns / 1ps
// ============================================================================
// qsv_sampler.v  -  hardware measurement (shot sampling) of a state vector
// ----------------------------------------------------------------------------
// Reproduces in hardware what AerSimulator does with "shots": for each shot a
// uniform random number r in [0,1) is drawn (xorshift32 PRNG) and the basis
// state k with  sum_{j<k} P(j) <= r < sum_{j<=k} P(j)  is selected, where
// P(j) = (re^2 + im^2) >> F  (Born rule, truncated like the probability unit).
// A histogram of n_shots outcomes is accumulated and can be read out.
// Pipeline: amplitude mux -> DSP squares -> accumulate/compare, so each shot
// takes 2^N + 4 clock cycles. If rounding makes sum P < 1 and r falls in the
// gap, the last basis state with nonzero probability is chosen.
// The PRNG sequence is bit-exact with python/qemu/engine.py (sample()).
// ============================================================================
module qsv_sampler #(
    parameter N_QUBITS  = 4,
    parameter WIDTH     = 16,
    parameter FRAC_BITS = 14,
    parameter SHOT_W    = 16,
    parameter [31:0] SEED = 32'h2545_F491
)(
    input  wire                           clk,
    input  wire                           rst,
    input  wire                           start,
    input  wire [SHOT_W-1:0]              n_shots,
    input  wire [(1<<N_QUBITS)*WIDTH-1:0] state_re_flat,
    input  wire [(1<<N_QUBITS)*WIDTH-1:0] state_im_flat,
    output reg                            busy,
    output reg                            done,
    input  wire [N_QUBITS-1:0]            hist_addr,
    output wire [SHOT_W-1:0]              hist_count,
    output reg                            sample_valid,
    output reg  [N_QUBITS-1:0]            sample
);
    localparam N   = N_QUBITS;
    localparam DIM = 1 << N;
    localparam W   = WIDTH;
    localparam F   = FRAC_BITS;
    localparam CW  = F + N + 3;
    localparam [1:0] S_IDLE = 2'd0, S_DRAW = 2'd1, S_SCAN = 2'd2, S_COMMIT = 2'd3;

    reg [1:0]        st;
    reg [31:0]       rng;
    reg [F-1:0]      r;
    reg [SHOT_W-1:0] left;
    reg [N:0]        cnt;
    reg [SHOT_W-1:0] hist [0:DIM-1];
    // pipeline
    reg              v1, v2;
    reg [N-1:0]      k1, k2;
    reg signed [W-1:0] re1, im1;
    reg [2*W-1:0]    sqr, sqi;
    reg [CW-1:0]     cum;
    reg              found;
    reg [N-1:0]      sel, lastnz;

    function [31:0] xorshift32;
        input [31:0] x;
        reg   [31:0] y;
        begin
            y = x ^ (x << 13);
            y = y ^ (y >> 17);
            xorshift32 = y ^ (y << 5);
        end
    endfunction

    wire [N-1:0]      kk   = cnt[N-1:0];
    wire [2*W:0]      p2   = sqr + sqi;
    wire [CW-1:0]     pk   = p2 >> F;
    wire [CW-1:0]     cum_n = cum + pk;
    wire [N-1:0]      pick = found ? sel : lastnz;

    assign hist_count = hist[hist_addr];

    integer j;
    always @(posedge clk) begin
        if (rst) begin
            st <= S_IDLE; busy <= 0; done <= 0; rng <= SEED; sample_valid <= 0;
            v1 <= 0; v2 <= 0; sample <= 0;
            for (j = 0; j < DIM; j = j + 1) hist[j] <= 0;
        end else begin
            sample_valid <= 1'b0;
            // ---- pipeline stage 1: amplitude mux
            v1  <= (st == S_SCAN) && (cnt < DIM);
            k1  <= kk;
            re1 <= state_re_flat[kk*W +: W];
            im1 <= state_im_flat[kk*W +: W];
            // ---- pipeline stage 2: squares
            v2  <= v1;  k2 <= k1;
            sqr <= re1 * re1;
            sqi <= im1 * im1;

            case (st)
                S_IDLE: if (start) begin
                    for (j = 0; j < DIM; j = j + 1) hist[j] <= 0;
                    left <= n_shots; busy <= 1; done <= 0;
                    st <= (n_shots == 0) ? S_IDLE : S_DRAW;
                    if (n_shots == 0) begin busy <= 0; done <= 1; end
                end
                S_DRAW: begin
                    r   <= rng[31 -: F];
                    rng <= xorshift32(rng);
                    cnt <= 0; cum <= 0; found <= 0; lastnz <= 0;
                    st  <= S_SCAN;
                end
                S_SCAN: begin
                    cnt <= cnt + 1;
                    // ---- pipeline stage 3: cumulative compare
                    if (v2) begin
                        cum <= cum_n;
                        if (!found && ({{(CW-F){1'b0}}, r} < cum_n)) begin
                            found <= 1'b1; sel <= k2;
                        end
                        if (pk != 0) lastnz <= k2;
                    end
                    if (cnt == DIM + 1) st <= S_COMMIT;
                end
                S_COMMIT: begin
                    hist[pick]   <= hist[pick] + 1'b1;
                    sample       <= pick;
                    sample_valid <= 1'b1;
                    left         <= left - 1'b1;
                    if (left == 1) begin busy <= 0; done <= 1; st <= S_IDLE; end
                    else            st <= S_DRAW;
                end
            endcase
        end
    end
endmodule

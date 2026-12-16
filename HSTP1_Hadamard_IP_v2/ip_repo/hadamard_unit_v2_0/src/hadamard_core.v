`timescale 1ns / 1ps
// ============================================================================
// hadamard_core.v  -  Hadamard Butterfly Core v2.0 (HSTP1, PCCOE Pune)
//
// Enhanced version of the submitted hadamard_stage_configurable (v1.0).
// The arithmetic of v1.0 is kept:   out_a = (a + b) / sqrt2
//                                   out_b = (a - b) / sqrt2
// on complex Q2.F fixed-point amplitudes, with a guard bit on the pre-adder.
//
// New in v2.0
//   * PIPE_STAGES 0..3   (0 = combinational like v1.0, 3 = fully pipelined:
//                         pre-adder | multiplier | round/saturate | output)
//   * valid / ready handshake with back-pressure, USER tag and LAST sideband
//   * LANES parallel butterflies (LANES amplitude pairs per clock)
//   * run-time operation (in_op, 3 bits)
//         op[1:0] = 0  H        (a+b)/sqrt2 , (a-b)/sqrt2     Hadamard
//                 = 1  BYPASS    a          ,  b               identity
//                 = 2  SUMDIFF   a+b        ,  a-b             unscaled WHT butterfly
//                 = 3  HALF     (a+b)/2     , (a-b)/2          exact-scaled butterfly
//         op[2]   = 1  swap the two outputs (X after the butterfly):
//                      H+swap = X.H = RY(pi/2),  BYPASS+swap = Pauli-X
//     SUMDIFF followed by HALF on the next qubit gives exactly (1/sqrt2)^2,
//     i.e. H(x)H with NO irrational constant -> "exact normalisation"
//     (used by hadamard_wht.v).
//   * ROUND_MODE 0 truncate (v1.0), 1 round-half-up, 2 convergent (half-even)
//   * SATURATE  1 clamp + overflow flag, 0 wrap (v1.0 behaviour)
//   * 1/sqrt2 constant computed exactly for ANY FRAC_BITS (no hand-typed
//     constants); INV_SQRT2_OVR lets you reproduce v1.0 bit-exactly
//   * MULT_STYLE 0 = DSP48 multipliers (scale chosen before the DSP)
//                1 = multiplier-less: canonical-signed-digit shift-add chain
//                    for 1/sqrt2, generated automatically for any FRAC_BITS
//
// Backward compatibility: PIPE_STAGES=0, ROUND_MODE=0, SATURATE=0,
// INV_SQRT2_OVR=<v1 constant>, in_op=0  ->  bit-identical to v1.0
// (proved by sim/tb_hadamard/tb_hadamard_legacy.v).
//
// Latency = PIPE_STAGES clock cycles. Throughput = LANES pairs / clock.
// Port data are packed per lane: lane k occupies bits [k*WIDTH +: WIDTH].
// ============================================================================
module hadamard_core #(
    parameter integer WIDTH         = 16,  // word length (Q2.F)
    parameter integer FRAC_BITS     = 14,  // fractional bits F, 1..WIDTH-2
    parameter integer LANES         = 1,   // parallel butterflies
    parameter integer PIPE_STAGES   = 3,   // 0..3
    parameter integer ROUND_MODE    = 1,   // 0 trunc, 1 half-up, 2 convergent
    parameter integer SATURATE      = 1,   // 1 saturate, 0 wrap
    parameter integer MULT_STYLE    = 0,   // 0 DSP48, 1 LUT (multiplier-less)
    parameter integer USER_W        = 8,   // user tag width
    parameter integer INV_SQRT2_OVR = 0    // 0 = exact round(2^F/sqrt2)
)(
    input  wire                     clk,
    input  wire                     rst_n,      // synchronous, active low
    // ---- input beat
    input  wire                     in_valid,
    output wire                     in_ready,
    input  wire [2:0]               in_op,
    input  wire [USER_W-1:0]        in_user,
    input  wire                     in_last,
    input  wire [LANES*WIDTH-1:0]   a_re, a_im, b_re, b_im,
    // ---- output beat
    output wire                     out_valid,
    input  wire                     out_ready,
    output wire [2:0]               out_op,
    output wire [USER_W-1:0]        out_user,
    output wire                     out_last,
    output wire [LANES*WIDTH-1:0]   out_a_re, out_a_im, out_b_re, out_b_im,
    output wire [LANES-1:0]         out_ovf     // per-lane overflow / saturation
);
    // ------------------------------------------------------------------ consts
    // round(2^F / sqrt2) = (isqrt(2^(2F+1)) + 1) >> 1, exact integer arithmetic
    function [63:0] inv_sqrt2_q;
        input integer frac;
        reg [127:0] num, res, bitv;
        integer i;
        begin
            num  = 128'd1 << (2*frac + 1);
            res  = 128'd0;
            bitv = 128'd1 << 126;
            for (i = 0; i < 64; i = i + 1) begin
                if (num >= res + bitv) begin
                    num = num - (res + bitv);
                    res = (res >> 1) + bitv;
                end else
                    res = res >> 1;
                bitv = bitv >> 2;
            end
            inv_sqrt2_q = (res + 1) >> 1;
        end
    endfunction

    // canonical signed digit recoding of a constant: 2 bits per digit
    // (01 = +1, 11 = -1, 00 = 0), digit i at bits [2i+1:2i]
    function [127:0] csd_of;
        input [63:0] kin;
        reg [64:0] x;
        integer i;
        begin
            csd_of = 128'd0; x = {1'b0, kin};
            for (i = 0; i < 64; i = i + 1) begin
                if (x[0]) begin
                    if (x[1]) begin csd_of[2*i +: 2] = 2'b11; x = x + 1; end   // ...11 -> -1
                    else      begin csd_of[2*i +: 2] = 2'b01; x = x - 1; end   // ...01 -> +1
                end
                x = x >> 1;
            end
        end
    endfunction

    localparam integer W   = WIDTH;
    localparam integer F   = FRAC_BITS;
    localparam integer XW  = W + 1;          // pre-adder width (guard bit)
    localparam integer PW  = XW + W;         // product width
    localparam [63:0]  K64 = (INV_SQRT2_OVR != 0) ? INV_SQRT2_OVR : inv_sqrt2_q(F);
    localparam signed [W-1:0] KINV = K64[W-1:0];
    localparam [127:0] KCSD = csd_of(K64);

    localparam [0:0] EN1 = (PIPE_STAGES >= 2);   // after pre-adder
    localparam [0:0] EN2 = (PIPE_STAGES >= 3);   // after multiplier
    localparam [0:0] EN3 = (PIPE_STAGES >= 1);   // output register

    localparam [1:0] OP_H = 2'd0, OP_BYP = 2'd1, OP_HALF = 2'd3;

    // synthesis-time parameter checks
    initial begin
        if (F < 1 || F > W - 2) begin
            $display("ERROR hadamard_core: need 1 <= FRAC_BITS <= WIDTH-2 (Q2.F)"); $finish;
        end
        if (PIPE_STAGES < 0 || PIPE_STAGES > 3) begin
            $display("ERROR hadamard_core: PIPE_STAGES must be 0..3"); $finish;
        end
    end

    // ------------------------------------------------------------ handshake
    wire v0 = in_valid;
    wire v1, v2, v3;
    wire ce = (PIPE_STAGES == 0) ? out_ready : (out_ready | ~out_valid);
    assign in_ready  = ce;
    assign out_valid = v3;

    had_vreg #(EN1) uv1 (clk, rst_n, ce, v0, v1);
    had_vreg #(EN2) uv2 (clk, rst_n, ce, v1, v2);
    had_vreg #(EN3) uv3 (clk, rst_n, ce, v2, v3);

    // sideband: op, user, last
    localparam integer SBW = 3 + USER_W + 1;
    wire [SBW-1:0] sb0 = {in_op, in_user, in_last};
    wire [SBW-1:0] sb1, sb2, sb3;
    had_preg #(SBW, EN1) us1 (clk, ce, sb0, sb1);
    had_preg #(SBW, EN2) us2 (clk, ce, sb1, sb2);
    had_preg #(SBW, EN3) us3 (clk, ce, sb2, sb3);
    assign {out_op, out_user, out_last} = sb3;

    wire [1:0] op_s0 = in_op[1:0];
    wire [1:0] op_s1 = sb1[SBW-2 -: 2];      // op[1:0] after stage 1
    wire       sw_s2 = sb2[SBW-1];           // op[2]   after stage 2

    // --------------------------------------------------------------- lanes
    genvar L, C, D;
    generate
        for (L = 0; L < LANES; L = L + 1) begin : g_lane
            wire signed [W-1:0] ar = a_re[L*W +: W], ai = a_im[L*W +: W];
            wire signed [W-1:0] br = b_re[L*W +: W], bi = b_im[L*W +: W];

            // ---- stage 0: pre-adder with guard bit (exactly as v1.0)
            wire signed [XW-1:0] s_re = {ar[W-1], ar} + {br[W-1], br};
            wire signed [XW-1:0] s_im = {ai[W-1], ai} + {bi[W-1], bi};
            wire signed [XW-1:0] d_re = {ar[W-1], ar} - {br[W-1], br};
            wire signed [XW-1:0] d_im = {ai[W-1], ai} - {bi[W-1], bi};
            wire byp = (op_s0 == OP_BYP);
            // x[0]=a_re path, x[1]=a_im, x[2]=b_re, x[3]=b_im
            wire [4*XW-1:0] x0 = byp ? {{bi[W-1], bi}, {br[W-1], br}, {ai[W-1], ai}, {ar[W-1], ar}}
                                     : {d_im, d_re, s_im, s_re};
            wire [4*XW-1:0] x1;
            had_preg #(4*XW, EN1) ux (clk, ce, x0, x1);

            // ---- stage 1: scaling (constant multiplier or exact shift)
            wire [4*PW-1:0] p1, p2;
            wire [3:0]      ov3;
            wire [4*W-1:0]  y2, y3;
            // DSP style : the scale factor is selected BEFORE the multiplier
            //             (1/sqrt2, 1.0 or 0.5) -> one DSP48 per channel, no
            //             wide product multiplexer
            // LUT style : constant 1/sqrt2 multiplier (shift-add) and exact
            //             shifts for 1.0 / 0.5, multiplexed after
            localparam signed [W-1:0] KONE  = {{(W-1){1'b0}}, 1'b1} << F;
            localparam signed [W-1:0] KHALF = {{(W-1){1'b0}}, 1'b1} << (F - 1);
            wire signed [W-1:0] ksel = (op_s1 == OP_H)    ? KINV  :
                                       (op_s1 == OP_HALF) ? KHALF : KONE;
            for (C = 0; C < 4; C = C + 1) begin : g_ch
                wire signed [XW-1:0] xc = x1[C*XW +: XW];
                if (MULT_STYLE == 0) begin : g_dsp
                    (* use_dsp = "yes" *) wire signed [PW-1:0] prod = xc * ksel;
                    assign p1[C*PW +: PW] = prod;
                end else begin : g_lut
                    // multiplier-less: x * 1/sqrt2 as a CSD shift-add chain
                    wire signed [PW-1:0] xe = {{(PW-XW){xc[XW-1]}}, xc};
                    for (D = 0; D < W; D = D + 1) begin : g_csd
                        wire signed [PW-1:0] prev, nxt;
                        if (D == 0) begin : g_first assign prev = {PW{1'b0}}; end
                        else        begin : g_next  assign prev = g_csd[D-1].nxt; end
                        if (KCSD[2*D +: 2] == 2'b01)      begin : g_p assign nxt = prev + (xe <<< D); end
                        else if (KCSD[2*D +: 2] == 2'b11) begin : g_m assign nxt = prev - (xe <<< D); end
                        else                              begin : g_z assign nxt = prev; end
                    end
                    wire signed [PW-1:0] p_one  = xe <<< F;        // x * 1.0 (exact)
                    wire signed [PW-1:0] p_half = xe <<< (F - 1);  // x * 0.5 (exact)
                    assign p1[C*PW +: PW] = (op_s1 == OP_H)    ? g_csd[W-1].nxt :
                                            (op_s1 == OP_HALF) ? p_half : p_one;
                end
            end
            had_preg #(4*PW, EN2) up (clk, ce, p1, p2);

            // ---- stage 2: rounding + saturation, optional output swap
            wire [4*W-1:0] r2;
            wire [3:0]     o2;
            for (C = 0; C < 4; C = C + 1) begin : g_rs
                had_rnd_sat #(.IW(PW), .W(W), .F(F), .RM(ROUND_MODE), .SAT(SATURATE))
                    urs (.p(p2[C*PW +: PW]), .y(r2[C*W +: W]), .ovf(o2[C]));
            end
            // swap a <-> b outputs when op[2] = 1
            assign y2 = sw_s2 ? {r2[1*W +: W], r2[0*W +: W], r2[3*W +: W], r2[2*W +: W]} : r2;
            wire ovl2 = |o2;
            wire ovl3;
            had_preg #(4*W, EN3) uy (clk, ce, y2, y3);
            had_preg #(1,   EN3) uo (clk, ce, ovl2, ovl3);

            assign out_a_re[L*W +: W] = y3[0*W +: W];
            assign out_a_im[L*W +: W] = y3[1*W +: W];
            assign out_b_re[L*W +: W] = y3[2*W +: W];
            assign out_b_im[L*W +: W] = y3[3*W +: W];
            assign out_ovf[L]         = ovl3;
        end
    endgenerate
endmodule

// ----------------------------------------------------------------------------
// round (shift right by F) + saturate/wrap to W bits
// ----------------------------------------------------------------------------
module had_rnd_sat #(
    parameter integer IW  = 33,
    parameter integer W   = 16,
    parameter integer F   = 14,
    parameter integer RM  = 1,
    parameter integer SAT = 1
)(
    input  wire signed [IW-1:0] p,
    output wire signed [W-1:0]  y,
    output wire                 ovf
);
    localparam integer SW = IW + 1 - F;
    wire signed [IW:0] pe = {p[IW-1], p};
    wire signed [IW:0] half   = {{IW{1'b0}}, 1'b1} << (F - 1);           // 2^(F-1)
    wire signed [IW:0] halfm1 = half - 1;
    wire signed [IW:0] bias   = (RM == 0) ? {(IW+1){1'b0}} :
                                (RM == 1) ? half :
                                            halfm1 + {{IW{1'b0}}, p[F]};
    wire signed [IW:0] t  = pe + bias;
    wire signed [SW-1:0] sh = t[IW:F];                                     // arithmetic >>> F
    // in range <=> the bits above the W-bit result are all copies of its sign
    wire [SW-W:0] top = sh[SW-1:W-1];
    assign ovf = ~(&top | ~|top);
    wire neg = sh[SW-1];
    wire [W-1:0] sat_v = neg ? {1'b1, {(W-1){1'b0}}} : {1'b0, {(W-1){1'b1}}};
    assign y = (SAT != 0 && ovf) ? sat_v : sh[W-1:0];
endmodule

// ----------------------------------------------------------------------------
// optional pipeline registers (EN = 0 -> wire). Data regs have no reset so
// Vivado can absorb them into DSP48E1 A/B/M/P registers.
// ----------------------------------------------------------------------------
module had_preg #(parameter integer N = 1, parameter EN = 1) (
    input wire clk, input wire ce, input wire [N-1:0] d, output wire [N-1:0] q);
    generate
        if (EN) begin : g_r
            reg [N-1:0] r = {N{1'b0}};
            always @(posedge clk) if (ce) r <= d;
            assign q = r;
        end else begin : g_w
            assign q = d;
        end
    endgenerate
endmodule

module had_vreg #(parameter EN = 1) (
    input wire clk, input wire rst_n, input wire ce, input wire d, output wire q);
    generate
        if (EN) begin : g_r
            reg r = 1'b0;
            always @(posedge clk)
                if (!rst_n)  r <= 1'b0;
                else if (ce) r <= d;
            assign q = r;
        end else begin : g_w
            assign q = d;
        end
    endgenerate
endmodule

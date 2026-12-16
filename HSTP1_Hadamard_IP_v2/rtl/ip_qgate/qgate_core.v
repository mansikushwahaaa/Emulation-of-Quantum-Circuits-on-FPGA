`timescale 1ns / 1ps
// ============================================================================
// qgate_core.v  -  Pipelined, precision-configurable single-qubit gate unit
// HSTP1 "Emulation of Quantum Circuits on FPGA"  -  enhanced IP (v2.0)
// ----------------------------------------------------------------------------
// Generalises the baseline hadamard_stage_configurable:
//   * 11 run-time selectable gates per beat: I X Y Z H S Sdg T Tdg SX SXdg
//     + optional generic 2x2 complex unitary U (u_coef port)
//   * all fixed gates share ONE datapath: pre-adder (W+1 bits, clamped with
//     overflow flag; exact for every normalised state) -> 4 multipliers by a
//     selectable constant {1, 1/sqrt2, 1/2} -> round -> saturate
//   * PIPE_STAGES = 0..3 (0 = purely combinational, legacy behaviour)
//   * ROUND_MODE  = 0 truncate (legacy, bit-exact with baseline)
//                   1 round-half-up, 2 convergent (round-half-even)
//   * SATURATE    = 1 clamps on overflow, 0 wraps; out_ovf flags both
//   * INV_SQRT2 is computed at elaboration as round(2^F/sqrt2); set
//     INV_SQRT2_OVR to force a value (e.g. 2965822 = baseline 24-bit const)
//   * valid/ready handshake with full back-pressure; TAG passes through
//     (used by the state-vector engine to carry the amplitude index)
// Amplitude format: signed Q2.F, 1.0 = 2^F  (requires 1 <= F <= WIDTH-2)
// Data ordering   : a = amplitude with target qubit = 0, b = target qubit = 1
//                   out = G * [a ; b]
// Latency         : PIPE_STAGES clock cycles, throughput 1 pair / cycle
// ============================================================================
module qgate_core #(
    parameter WIDTH            = 16,
    parameter FRAC_BITS        = 14,
    parameter PIPE_STAGES      = 3,
    parameter ROUND_MODE       = 0,
    parameter SATURATE         = 1,
    parameter ENABLE_GENERIC_U = 1,
    parameter TAG_W            = 8,
    parameter INV_SQRT2_OVR    = 0
)(
    input  wire                    clk,
    input  wire                    rst,
    // ---- input beat ----
    input  wire                    in_valid,
    output wire                    in_ready,
    input  wire [3:0]              in_op,
    input  wire [TAG_W-1:0]        in_tag,
    input  wire signed [WIDTH-1:0] a_re,
    input  wire signed [WIDTH-1:0] a_im,
    input  wire signed [WIDTH-1:0] b_re,
    input  wire signed [WIDTH-1:0] b_im,
    // {u11_im,u11_re,u10_im,u10_re,u01_im,u01_re,u00_im,u00_re}, Q2.F each
    input  wire [8*WIDTH-1:0]      u_coef,
    // ---- output beat ----
    output wire                    out_valid,
    input  wire                    out_ready,
    output wire [3:0]              out_op,
    output wire [TAG_W-1:0]        out_tag,
    output wire signed [WIDTH-1:0] out_a_re,
    output wire signed [WIDTH-1:0] out_a_im,
    output wire signed [WIDTH-1:0] out_b_re,
    output wire signed [WIDTH-1:0] out_b_im,
    output wire                    out_ovf
);
    `include "qgate_defs.vh"

    // ------------------------------------------------------------------ sizes
    localparam W  = WIDTH;
    localparam F  = FRAC_BITS;
    localparam PX = W + 3;          // raw pre-adder width (4-term sums)
    localparam PW = W + 1;          // multiplier operand after clamp (1 guard bit,
                                    // as baseline; 17x16 / 25x24 fit DSP48E1 ports)
    localparam MW = PW + W;         // fixed-gate product width
    localparam GW = 2 * W;          // generic-U product width
    localparam SW = 2 * W + 3;      // rounding / saturation width
    localparam EN_A = (PIPE_STAGES >= 3) ? 1 : 0;   // after pre-adder
    localparam EN_B = (PIPE_STAGES >= 2) ? 1 : 0;   // after multipliers
    localparam EN_C = (PIPE_STAGES >= 1) ? 1 : 0;   // output register

    localparam [63:0]         INV_CALC = qf_inv_sqrt2(F);
    localparam signed [W-1:0] K_INV  = (INV_SQRT2_OVR != 0) ? INV_SQRT2_OVR : INV_CALC;
    localparam signed [W-1:0] K_ONE  = (1 << F);
    localparam signed [W-1:0] K_HALF = (1 << (F - 1));
    localparam signed [SW-1:0] RBIAS = (1 << (F - 1));
    localparam signed [SW-1:0] MAXV  = (1 << (W - 1)) - 1;
    localparam signed [SW-1:0] MINV  = -(1 << (W - 1));
    localparam signed [PW-1:0] PMAX  = {1'b0, {(PW-1){1'b1}}};
    localparam signed [PW-1:0] PMIN  = {1'b1, {(PW-1){1'b0}}};

    // ------------------------------------------------------------ handshake
    wire ce;
    wire vA, vB, vC;
    assign ce        = (PIPE_STAGES == 0) ? out_ready : (~vC | out_ready);
    assign in_ready  = ce;
    assign out_valid = vC;

    qpipe_vld #(.EN(EN_A)) u_vA (.clk(clk), .rst(rst), .ce(ce), .d(in_valid), .q(vA));
    qpipe_vld #(.EN(EN_B)) u_vB (.clk(clk), .rst(rst), .ce(ce), .d(vA),       .q(vB));
    qpipe_vld #(.EN(EN_C)) u_vC (.clk(clk), .rst(rst), .ce(ce), .d(vB),       .q(vC));

    // ================================================================ STAGE 0
    // opcode decode + pre-adder (shared by all fixed gates)
    wire signed [PX-1:0] xar = {{3{a_re[W-1]}}, a_re};
    wire signed [PX-1:0] xai = {{3{a_im[W-1]}}, a_im};
    wire signed [PX-1:0] xbr = {{3{b_re[W-1]}}, b_re};
    wire signed [PX-1:0] xbi = {{3{b_im[W-1]}}, b_im};

    reg signed [PX-1:0] s0, s1, s2, s3;
    reg [1:0]           c0, c1, c2, c3;

    always @* begin
        s0 = xar; s1 = xai; s2 = xbr; s3 = xbi;
        c0 = QC_ONE; c1 = QC_ONE; c2 = QC_ONE; c3 = QC_ONE;
        case (in_op)
            QOP_X:   begin s0 = xbr; s1 = xbi; s2 = xar; s3 = xai; end
            QOP_Y:   begin s0 = xbi; s1 = -xbr; s2 = -xai; s3 = xar; end
            QOP_Z:   begin s2 = -xbr; s3 = -xbi; end
            QOP_H:   begin
                         s0 = xar + xbr; s1 = xai + xbi;
                         s2 = xar - xbr; s3 = xai - xbi;
                         c0 = QC_INV; c1 = QC_INV; c2 = QC_INV; c3 = QC_INV;
                     end
            QOP_S:   begin s2 = -xbi; s3 = xbr; end
            QOP_SDG: begin s2 = xbi;  s3 = -xbr; end
            QOP_T:   begin s2 = xbr - xbi; s3 = xbr + xbi; c2 = QC_INV; c3 = QC_INV; end
            QOP_TDG: begin s2 = xbr + xbi; s3 = xbi - xbr; c2 = QC_INV; c3 = QC_INV; end
            QOP_SX:  begin
                         s0 = xar + xbr - xai + xbi;  s1 = xai + xbi + xar - xbr;
                         s2 = xar + xai + xbr - xbi;  s3 = xai - xar + xbr + xbi;
                         c0 = QC_HALF; c1 = QC_HALF; c2 = QC_HALF; c3 = QC_HALF;
                     end
            QOP_SXDG:begin
                         s0 = xar + xai + xbr - xbi;  s1 = xai - xar + xbr + xbi;
                         s2 = xar + xbr - xai + xbi;  s3 = xai + xbi + xar - xbr;
                         c0 = QC_HALF; c1 = QC_HALF; c2 = QC_HALF; c3 = QC_HALF;
                     end
            default: ;  // I, reserved, U (U uses the generic path)
        endcase
    end

    // clamp the pre-adder result to PW bits (only reachable for |x| >= 1)
    function [PW:0] pre_clamp;              // {ovf, value}
        input signed [PX-1:0] v;
        begin
            if (v[PX-1:PW-1] != {(PX-PW+1){v[PX-1]}})
                pre_clamp = {1'b1, (v[PX-1] ? PMIN : PMAX)};
            else
                pre_clamp = {1'b0, v[PW-1:0]};
        end
    endfunction

    wire [PW:0] k0 = pre_clamp(s0);
    wire [PW:0] k1 = pre_clamp(s1);
    wire [PW:0] k2 = pre_clamp(s2);
    wire [PW:0] k3 = pre_clamp(s3);

    wire gsel0   = (ENABLE_GENERIC_U != 0) && (in_op == QOP_U);
    wire preovf0 = ~gsel0 & (k0[PW] | k1[PW] | k2[PW] | k3[PW]);

    localparam BA = TAG_W + 4 + 2 + 4*PW + 8 + 4*W + 8*W;
    wire [BA-1:0] busA_d = {in_tag, in_op, gsel0, preovf0,
                            k3[PW-1:0], k2[PW-1:0], k1[PW-1:0], k0[PW-1:0],
                            c3, c2, c1, c0,
                            b_im, b_re, a_im, a_re, u_coef};
    wire [BA-1:0] busA;
    qpipe_reg #(.W(BA), .EN(EN_A)) u_regA (.clk(clk), .ce(ce), .d(busA_d), .q(busA));

    // ================================================================ STAGE 1
    // unpack
    wire [8*W-1:0]       uA   = busA[8*W-1:0];
    wire signed [W-1:0]  ar1  = busA[8*W +: W];
    wire signed [W-1:0]  ai1  = busA[9*W +: W];
    wire signed [W-1:0]  br1  = busA[10*W +: W];
    wire signed [W-1:0]  bi1  = busA[11*W +: W];
    localparam OC = 12*W;
    wire [1:0]           cc0  = busA[OC +: 2];
    wire [1:0]           cc1  = busA[OC+2 +: 2];
    wire [1:0]           cc2  = busA[OC+4 +: 2];
    wire [1:0]           cc3  = busA[OC+6 +: 2];
    localparam OP = OC + 8;
    wire signed [PW-1:0] p0   = busA[OP +: PW];
    wire signed [PW-1:0] p1   = busA[OP+PW +: PW];
    wire signed [PW-1:0] p2   = busA[OP+2*PW +: PW];
    wire signed [PW-1:0] p3   = busA[OP+3*PW +: PW];
    localparam OT = OP + 4*PW;
    wire                 povA = busA[OT];
    wire                 gsA  = busA[OT+1];
    wire [3:0]           opA  = busA[OT+2 +: 4];
    wire [TAG_W-1:0]     tagA = busA[OT+6 +: TAG_W];

    function signed [W-1:0] coef;
        input [1:0] sel;
        begin
            case (sel)
                QC_INV:  coef = K_INV;
                QC_HALF: coef = K_HALF;
                default: coef = K_ONE;
            endcase
        end
    endfunction

    wire signed [W-1:0]  cv0 = coef(cc0);
    wire signed [W-1:0]  cv1 = coef(cc1);
    wire signed [W-1:0]  cv2 = coef(cc2);
    wire signed [W-1:0]  cv3 = coef(cc3);
    wire signed [MW-1:0] m0  = p0 * cv0;
    wire signed [MW-1:0] m1  = p1 * cv1;
    wire signed [MW-1:0] m2  = p2 * cv2;
    wire signed [MW-1:0] m3  = p3 * cv3;

    // generic 2x2 complex unitary: 16 real products
    wire [16*GW-1:0] gprod;
    generate
        if (ENABLE_GENERIC_U != 0) begin : g_gen
            wire signed [W-1:0] u00r = uA[0*W +: W], u00i = uA[1*W +: W];
            wire signed [W-1:0] u01r = uA[2*W +: W], u01i = uA[3*W +: W];
            wire signed [W-1:0] u10r = uA[4*W +: W], u10i = uA[5*W +: W];
            wire signed [W-1:0] u11r = uA[6*W +: W], u11i = uA[7*W +: W];
            wire signed [GW-1:0] g0  = u00r * ar1, g1  = u00i * ai1, g2  = u01r * br1, g3  = u01i * bi1;
            wire signed [GW-1:0] g4  = u00r * ai1, g5  = u00i * ar1, g6  = u01r * bi1, g7  = u01i * br1;
            wire signed [GW-1:0] g8  = u10r * ar1, g9  = u10i * ai1, g10 = u11r * br1, g11 = u11i * bi1;
            wire signed [GW-1:0] g12 = u10r * ai1, g13 = u10i * ar1, g14 = u11r * bi1, g15 = u11i * br1;
            assign gprod = {g15, g14, g13, g12, g11, g10, g9, g8, g7, g6, g5, g4, g3, g2, g1, g0};
        end else begin : g_nogen
            assign gprod = {16*GW{1'b0}};
        end
    endgenerate

    localparam BB = TAG_W + 4 + 2 + 4*MW + 16*GW;
    wire [BB-1:0] busB_d = {tagA, opA, gsA, povA, m3, m2, m1, m0, gprod};
    wire [BB-1:0] busB;
    qpipe_reg #(.W(BB), .EN(EN_B)) u_regB (.clk(clk), .ce(ce), .d(busB_d), .q(busB));

    // ================================================================ STAGE 2
    wire [16*GW-1:0]     gB   = busB[16*GW-1:0];
    localparam OM = 16*GW;
    wire signed [MW-1:0] mb0  = busB[OM +: MW];
    wire signed [MW-1:0] mb1  = busB[OM+MW +: MW];
    wire signed [MW-1:0] mb2  = busB[OM+2*MW +: MW];
    wire signed [MW-1:0] mb3  = busB[OM+3*MW +: MW];
    localparam OT2 = OM + 4*MW;
    wire                 povB = busB[OT2];
    wire                 gsB  = busB[OT2+1];
    wire [3:0]           opB  = busB[OT2+2 +: 4];
    wire [TAG_W-1:0]     tagB = busB[OT2+6 +: TAG_W];

    // sign-extended generic products (explicit wires keep simulators exact)
    wire signed [SW-1:0] gx [0:15];
    genvar gi;
    generate
        for (gi = 0; gi < 16; gi = gi + 1) begin : g_sx
            assign gx[gi] = {{(SW-GW){gB[gi*GW+GW-1]}}, gB[gi*GW +: GW]};
        end
    endgenerate

    wire signed [SW-1:0] gs0 = gx[0]  - gx[1]  + gx[2]  - gx[3];   // out_a re
    wire signed [SW-1:0] gs1 = gx[4]  + gx[5]  + gx[6]  + gx[7];   // out_a im
    wire signed [SW-1:0] gs2 = gx[8]  - gx[9]  + gx[10] - gx[11];  // out_b re
    wire signed [SW-1:0] gs3 = gx[12] + gx[13] + gx[14] + gx[15];  // out_b im

    wire signed [SW-1:0] v0 = gsB ? gs0 : {{(SW-MW){mb0[MW-1]}}, mb0};
    wire signed [SW-1:0] v1 = gsB ? gs1 : {{(SW-MW){mb1[MW-1]}}, mb1};
    wire signed [SW-1:0] v2 = gsB ? gs2 : {{(SW-MW){mb2[MW-1]}}, mb2};
    wire signed [SW-1:0] v3 = gsB ? gs3 : {{(SW-MW){mb3[MW-1]}}, mb3};

    // rescale by 2^-F with the selected rounding, then saturate / wrap
    function [W:0] rnd_sat;                 // {ovf, value}
        input signed [SW-1:0] v;
        reg   signed [SW-1:0] t, sh;
        reg                   ov;
        begin
            case (ROUND_MODE)
                1:       t = v + RBIAS;
                2:       t = v + RBIAS - 1 + $signed({{(SW-1){1'b0}}, v[F]});
                default: t = v;
            endcase
            sh = t >>> F;
            ov = (sh > MAXV) || (sh < MINV);
            if (ov && (SATURATE != 0))
                rnd_sat = {1'b1, (sh < 0) ? MINV[W-1:0] : MAXV[W-1:0]};
            else
                rnd_sat = {ov, sh[W-1:0]};
        end
    endfunction

    wire [W:0] r0 = rnd_sat(v0);
    wire [W:0] r1 = rnd_sat(v1);
    wire [W:0] r2 = rnd_sat(v2);
    wire [W:0] r3 = rnd_sat(v3);
    wire       ovfB = povB | r0[W] | r1[W] | r2[W] | r3[W];

    localparam BC = TAG_W + 4 + 1 + 4*W;
    wire [BC-1:0] busC_d = {tagB, opB, ovfB, r3[W-1:0], r2[W-1:0], r1[W-1:0], r0[W-1:0]};
    wire [BC-1:0] busC;
    qpipe_reg #(.W(BC), .EN(EN_C)) u_regC (.clk(clk), .ce(ce), .d(busC_d), .q(busC));

    assign out_a_re = busC[0*W +: W];
    assign out_a_im = busC[1*W +: W];
    assign out_b_re = busC[2*W +: W];
    assign out_b_im = busC[3*W +: W];
    assign out_ovf  = busC[4*W];
    assign out_op   = busC[4*W+1 +: 4];
    assign out_tag  = busC[4*W+5 +: TAG_W];

endmodule

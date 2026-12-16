// ============================================================================
// qgate_defs.vh  -  shared opcodes and constant functions (HSTP1 QEMU v2)
// Include INSIDE a module body:  `include "qgate_defs.vh"
// ============================================================================
// ---- single-qubit gate opcodes (4 bits) ------------------------------------
localparam [3:0] QOP_I    = 4'd0;   // identity
localparam [3:0] QOP_X    = 4'd1;   // Pauli-X  (bit flip)
localparam [3:0] QOP_Y    = 4'd2;   // Pauli-Y
localparam [3:0] QOP_Z    = 4'd3;   // Pauli-Z  (phase flip)
localparam [3:0] QOP_H    = 4'd4;   // Hadamard
localparam [3:0] QOP_S    = 4'd5;   // S   = diag(1, i)
localparam [3:0] QOP_SDG  = 4'd6;   // S^dagger
localparam [3:0] QOP_T    = 4'd7;   // T   = diag(1, e^{i pi/4})
localparam [3:0] QOP_TDG  = 4'd8;   // T^dagger
localparam [3:0] QOP_SX   = 4'd9;   // sqrt(X)
localparam [3:0] QOP_SXDG = 4'd10;  // sqrt(X)^dagger
localparam [3:0] QOP_U    = 4'd15;  // generic 2x2 complex unitary (u_coef)
// opcodes 11..14 are reserved and behave as identity

// ---- coefficient selectors used by the shared multiplier datapath ----------
localparam [1:0] QC_ONE  = 2'd0;    // x 1.0
localparam [1:0] QC_INV  = 2'd1;    // x 1/sqrt(2)
localparam [1:0] QC_HALF = 2'd2;    // x 1/2

// ---- round(2^frac / sqrt(2)) computed with exact integer arithmetic --------
// round(x) = (isqrt(2^(2F+1)) + 1) >> 1     (x = 2^F/sqrt2 is irrational)
// F=6 -> 45, F=14 -> 11585, F=22 -> 2965821 (nearest; baseline used 2965822)
function [63:0] qf_inv_sqrt2;
    input integer frac;
    reg [127:0] num, res, bitv;
    integer i;
    begin
        num  = 128'd1 << (2*frac + 1);
        res  = 128'd0;
        bitv = 128'd1 << 126;
        for (i = 0; i < 64; i = i + 1) begin
            if (bitv != 0) begin
                if (num >= res + bitv) begin
                    num = num - (res + bitv);
                    res = (res >> 1) + bitv;
                end else begin
                    res = res >> 1;
                end
                bitv = bitv >> 2;
            end
        end
        qf_inv_sqrt2 = (res + 1) >> 1;
    end
endfunction

function integer qf_clog2;
    input integer value;
    integer v;
    begin
        v = value - 1;
        for (qf_clog2 = 0; v > 0; qf_clog2 = qf_clog2 + 1) v = v >> 1;
    end
endfunction

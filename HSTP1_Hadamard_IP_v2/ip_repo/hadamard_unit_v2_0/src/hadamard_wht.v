`timescale 1ns / 1ps
// ============================================================================
// hadamard_wht.v  -  Hadamard Transform Engine (H on a qubit set / WHT)
//
// Streams in a state vector of 2^n complex amplitudes, applies a Hadamard to
// every qubit selected in cfg_mask (H^{(x)n} when all are selected), and
// streams the result out. One butterfly per clock through hadamard_core.
//
//   Applications
//     quantum : uniform superposition H^n|0>, Deutsch-Jozsa / Bernstein-
//               Vazirani / Simon oracles, Grover diffusion (H^n.R.H^n),
//               partial Hadamard layers (any qubit subset)
//     DSP     : fast Walsh-Hadamard transform (spreading codes, compression,
//               spectral analysis) -> cfg_norm = RAW or MEAN
//
//   cfg_norm  normalisation strategy (the research contribution):
//     0 SCALED  every pass multiplies by 1/sqrt2 (rounded constant, like v1.0)
//     1 EXACT   passes alternate SUMDIFF (x1) and HALF (x1/2): two Hadamards
//               cost one exact shift, no irrational constant. Only an odd
//               final pass uses 1/sqrt2. Removes the constant-error bias and
//               halves the number of rounding events.
//     2 RAW     unnormalised WHT  (a+b, a-b)      (integer DSP use)
//     3 MEAN    every pass (a+b)/2, (a-b)/2   ->  WHT / 2^n
//
//   Cycle count, m = number of selected qubits, P = PIPE_STAGES:
//     load 2^n  +  compute (n + 1 + m*(2^(n-1) + P + 1))  +  unload 2^n
//   (the compute term is reported on the 'cycles' output)
//
// Two modules:
//   hadamard_wht_ctrl : memory + sequencer, talks to an external core
//                       (lets hadamard_unit_axi share ONE core between the
//                       pair-stream mode and the transform mode)
//   hadamard_wht      : ctrl + its own hadamard_core (stand-alone use)
// ============================================================================
module hadamard_wht_ctrl #(
    parameter integer WIDTH       = 16,
    parameter integer MAX_QUBITS  = 5        // memory = 2^MAX_QUBITS amplitudes (2..10)
)(
    input  wire                   clk,
    input  wire                   rst_n,
    // configuration (sampled with the first input beat of a vector)
    input  wire [3:0]             cfg_nq,     // qubits n (1..MAX_QUBITS)
    input  wire [MAX_QUBITS-1:0]  cfg_mask,   // qubits that get a Hadamard
    input  wire [1:0]             cfg_norm,   // 0 SCALED 1 EXACT 2 RAW 3 MEAN
    // input stream (amplitudes in index order |0..0> ... |1..1>)
    input  wire                   s_valid,
    output wire                   s_ready,
    input  wire [WIDTH-1:0]       s_re, s_im,
    // output stream
    output wire                   m_valid,
    input  wire                   m_ready,
    output wire [WIDTH-1:0]       m_re, m_im,
    output wire                   m_last,
    output wire [MAX_QUBITS-1:0]  m_index,
    // external hadamard_core (LANES=1, USER_W=MAX_QUBITS, out_ready tied 1)
    output wire                   c_in_valid,
    input  wire                   c_in_ready,
    output wire [2:0]             c_in_op,
    output wire [MAX_QUBITS-1:0]  c_in_user,
    output wire [WIDTH-1:0]       c_a_re, c_a_im, c_b_re, c_b_im,
    input  wire                   c_out_valid,
    input  wire [MAX_QUBITS-1:0]  c_out_user,
    input  wire [WIDTH-1:0]       c_o_a_re, c_o_a_im, c_o_b_re, c_o_b_im,
    input  wire                   c_out_ovf,
    // status
    output wire                   busy,
    output reg                    done,       // 1-cycle pulse after last output
    output reg                    ovf,        // overflow in the last transform
    output reg  [31:0]            cycles,     // compute cycles of last transform
    output reg  [31:0]            n_transforms
);
    localparam integer AW = MAX_QUBITS;
    localparam integer N  = 1 << AW;
    localparam [3:0]   AW4 = AW;
    localparam [2:0] OP_H = 3'd0, OP_SUMDIFF = 3'd2, OP_HALF = 3'd3;
    localparam [2:0] S_LOAD = 3'd0, S_SEEK = 3'd1, S_ISSUE = 3'd2,
                     S_DRAIN = 3'd3, S_OUT = 3'd4;

    // ---- parity-banked state memory (conflict-free) ----------------------
    // The two indices of a butterfly differ in exactly one bit, so they have
    // opposite parity. Amplitude i lives in bank (^i) at address i>>1, so
    // every cycle needs ONE read and ONE write per bank -> each bank is a
    // simple-dual-port distributed RAM instead of a flip-flop array.
    localparam integer BW = 2 * WIDTH;
    localparam integer NB = (N / 2 > 1) ? N / 2 : 1;
    (* ram_style = "distributed" *) reg [BW-1:0] bank0 [0:NB-1];
    (* ram_style = "distributed" *) reg [BW-1:0] bank1 [0:NB-1];

    reg  [2:0]       state;
    reg  [3:0]       nq;
    reg  [AW-1:0]    mask;
    reg  [1:0]       norm;
    reg  [AW:0]      cnt;        // load / output counter
    reg  [AW:0]      len;        // 2^nq
    reg  [3:0]       tq;         // current target qubit
    reg  [3:0]       npass;      // selected qubits in total
    reg  [3:0]       jpass;      // passes done
    reg  [AW-1:0]    k;          // pair counter within a pass
    reg  [AW:0]      wr_cnt;     // pairs written back in this pass
    reg  [2:0]       pass_op;

    function [3:0] popcnt;
        input [AW-1:0] v;
        integer i;
        begin
            popcnt = 0;
            for (i = 0; i < AW; i = i + 1) popcnt = popcnt + v[i];
        end
    endfunction

    // valid qubit range mask for a given nq
    wire [3:0]    nq_in  = (cfg_nq == 0) ? 4'd1 : (cfg_nq > AW4) ? AW4 : cfg_nq;
    wire [AW-1:0] qmask_in = cfg_mask & ((1 << nq_in) - 1);

    wire [AW:0]   half   = len >> 1;                       // pairs per pass
    wire [AW-1:0] lowm   = (1 << tq) - 1;
    wire [AW-1:0] i0     = ((k & ~lowm) << 1) | (k & lowm);
    wire [AW-1:0] i1     = i0 | (1 << tq);
    wire [AW-1:0] w1     = c_out_user | (1 << tq);

    // ---- bank read ports (asynchronous)
    wire [AW-1:0] oidx = cnt[AW-1:0];
    wire          par0 = ^i0;                              // bank holding i0
    wire          in_out = (state == S_OUT);
    wire [AW-1:0] ra0 = in_out ? (oidx >> 1) : (par0 ? (i1 >> 1) : (i0 >> 1));
    wire [AW-1:0] ra1 = in_out ? (oidx >> 1) : (par0 ? (i0 >> 1) : (i1 >> 1));
    wire [BW-1:0] rd0 = bank0[ra0[AW-2:0]];
    wire [BW-1:0] rd1 = bank1[ra1[AW-2:0]];
    wire [BW-1:0] rda = par0 ? rd1 : rd0;                  // amplitude i0
    wire [BW-1:0] rdb = par0 ? rd0 : rd1;                  // amplitude i1
    wire [BW-1:0] rdo = (^oidx) ? rd1 : rd0;               // output amplitude

    // ---- streams / core requests
    assign s_ready    = (state == S_LOAD);
    assign m_valid    = (state == S_OUT);
    assign m_re       = rdo[WIDTH-1:0];
    assign m_im       = rdo[BW-1:WIDTH];
    assign m_last     = (state == S_OUT) && (cnt == len - 1);
    assign m_index    = cnt[AW-1:0];
    assign c_in_valid = (state == S_ISSUE);
    assign c_in_op    = pass_op;
    assign c_in_user  = i0;
    assign c_a_re = rda[WIDTH-1:0];  assign c_a_im = rda[BW-1:WIDTH];
    assign c_b_re = rdb[WIDTH-1:0];  assign c_b_im = rdb[BW-1:WIDTH];
    assign busy   = (state != S_LOAD) || (cnt != 0);

    wire load_fire  = s_valid  & s_ready;
    wire out_fire   = m_valid  & m_ready;
    wire issue_fire = c_in_valid & c_in_ready;

    // operation of the next pass (j = passes already done)
    function [2:0] op_for;
        input [1:0] nm; input [3:0] j; input [3:0] m;
        begin
            case (nm)
                2'd0: op_for = OP_H;
                2'd1: op_for = (m[0] && (j == m - 1)) ? OP_H :
                               (j[0] ? OP_HALF : OP_SUMDIFF);
                2'd2: op_for = OP_SUMDIFF;
                default: op_for = OP_HALF;
            endcase
        end
    endfunction

    // ---- bank write ports: one write per bank per cycle
    wire          wr_bf  = c_out_valid && (state == S_ISSUE || state == S_DRAIN);
    wire          wpar   = ^c_out_user;                    // bank of result a
    wire [AW-1:0] lidx   = cnt[AW-1:0];
    wire          we0    = load_fire ? ~(^lidx) : wr_bf;
    wire          we1    = load_fire ?  (^lidx) : wr_bf;
    wire [AW-1:0] wa0    = load_fire ? (lidx >> 1) : (wpar ? (w1 >> 1) : (c_out_user >> 1));
    wire [AW-1:0] wa1    = load_fire ? (lidx >> 1) : (wpar ? (c_out_user >> 1) : (w1 >> 1));
    wire [BW-1:0] wres_a = {c_o_a_im, c_o_a_re};
    wire [BW-1:0] wres_b = {c_o_b_im, c_o_b_re};
    wire [BW-1:0] wd0    = load_fire ? {s_im, s_re} : (wpar ? wres_b : wres_a);
    wire [BW-1:0] wd1    = load_fire ? {s_im, s_re} : (wpar ? wres_a : wres_b);
    always @(posedge clk) begin
        if (we0) bank0[wa0[AW-2:0]] <= wd0;
        if (we1) bank1[wa1[AW-2:0]] <= wd1;
    end

    // ---- sequencer
    always @(posedge clk) begin
        done <= 1'b0;
        if (!rst_n) begin
            state <= S_LOAD; cnt <= 0; len <= 2; nq <= 1; mask <= 0; norm <= 0;
            tq <= 0; npass <= 0; jpass <= 0; k <= 0; wr_cnt <= 0; pass_op <= OP_H;
            ovf <= 1'b0; cycles <= 0; n_transforms <= 0;
        end else begin
            if (state != S_LOAD && state != S_OUT) cycles <= cycles + 1;
            if (c_out_valid && c_out_ovf && (state == S_ISSUE || state == S_DRAIN)) ovf <= 1'b1;
            if (c_out_valid && (state == S_ISSUE || state == S_DRAIN)) wr_cnt <= wr_cnt + 1;
            case (state)
            S_LOAD: if (load_fire) begin
                if (cnt == 0) begin                       // latch configuration
                    nq    <= nq_in;
                    len   <= (1 << nq_in);
                    mask  <= qmask_in;
                    norm  <= cfg_norm;
                    npass <= popcnt(qmask_in);
                end
                if (((cnt == 0) ? ((1 << nq_in) - 1) : (len - 1)) == cnt) begin
                    cnt <= 0; tq <= 0; jpass <= 0; ovf <= 1'b0; cycles <= 0;
                    state <= S_SEEK;
                end else
                    cnt <= cnt + 1;
            end
            S_SEEK: begin
                if (tq >= nq) begin
                    state <= S_OUT; cnt <= 0;
                end else if (mask[tq]) begin
                    k <= 0; wr_cnt <= 0;
                    pass_op <= op_for(norm, jpass, npass);
                    state <= S_ISSUE;
                end else
                    tq <= tq + 1;
            end
            S_ISSUE: if (issue_fire) begin
                if ({1'b0, k} == half - 1) state <= S_DRAIN;
                else                       k <= k + 1;
            end
            S_DRAIN: if (wr_cnt == half) begin
                jpass <= jpass + 1;
                tq    <= tq + 1;
                state <= S_SEEK;
            end
            S_OUT: if (out_fire) begin
                if (cnt == len - 1) begin
                    cnt <= 0; state <= S_LOAD; done <= 1'b1;
                    n_transforms <= n_transforms + 1;
                end else
                    cnt <= cnt + 1;
            end
            default: state <= S_LOAD;
            endcase
        end
    end
endmodule

// ============================================================================
// stand-alone transform engine = controller + its own butterfly core
// ============================================================================
module hadamard_wht #(
    parameter integer WIDTH         = 16,
    parameter integer FRAC_BITS     = 14,
    parameter integer MAX_QUBITS    = 5,
    parameter integer PIPE_STAGES   = 3,
    parameter integer ROUND_MODE    = 1,
    parameter integer SATURATE      = 1,
    parameter integer MULT_STYLE    = 0,
    parameter integer INV_SQRT2_OVR = 0
)(
    input  wire                   clk,
    input  wire                   rst_n,
    input  wire [3:0]             cfg_nq,
    input  wire [MAX_QUBITS-1:0]  cfg_mask,
    input  wire [1:0]             cfg_norm,
    input  wire                   s_valid,
    output wire                   s_ready,
    input  wire [WIDTH-1:0]       s_re, s_im,
    output wire                   m_valid,
    input  wire                   m_ready,
    output wire [WIDTH-1:0]       m_re, m_im,
    output wire                   m_last,
    output wire [MAX_QUBITS-1:0]  m_index,
    output wire                   busy,
    output wire                   done,
    output wire                   ovf,
    output wire [31:0]            cycles,
    output wire [31:0]            n_transforms
);
    wire                  civ, cir, cov, covf;
    wire [2:0]            cop, coop;
    wire [MAX_QUBITS-1:0] cu, cou;
    wire [WIDTH-1:0]      ar, ai, br, bi, oar, oai, obr, obi;
    wire                  col;

    hadamard_wht_ctrl #(.WIDTH(WIDTH), .MAX_QUBITS(MAX_QUBITS)) u_ctrl (
        .clk(clk), .rst_n(rst_n), .cfg_nq(cfg_nq), .cfg_mask(cfg_mask), .cfg_norm(cfg_norm),
        .s_valid(s_valid), .s_ready(s_ready), .s_re(s_re), .s_im(s_im),
        .m_valid(m_valid), .m_ready(m_ready), .m_re(m_re), .m_im(m_im),
        .m_last(m_last), .m_index(m_index),
        .c_in_valid(civ), .c_in_ready(cir), .c_in_op(cop), .c_in_user(cu),
        .c_a_re(ar), .c_a_im(ai), .c_b_re(br), .c_b_im(bi),
        .c_out_valid(cov), .c_out_user(cou),
        .c_o_a_re(oar), .c_o_a_im(oai), .c_o_b_re(obr), .c_o_b_im(obi), .c_out_ovf(covf),
        .busy(busy), .done(done), .ovf(ovf), .cycles(cycles), .n_transforms(n_transforms));

    hadamard_core #(.WIDTH(WIDTH), .FRAC_BITS(FRAC_BITS), .LANES(1), .PIPE_STAGES(PIPE_STAGES),
        .ROUND_MODE(ROUND_MODE), .SATURATE(SATURATE), .MULT_STYLE(MULT_STYLE),
        .USER_W(MAX_QUBITS), .INV_SQRT2_OVR(INV_SQRT2_OVR)) u_core (
        .clk(clk), .rst_n(rst_n),
        .in_valid(civ), .in_ready(cir), .in_op(cop), .in_user(cu), .in_last(1'b0),
        .a_re(ar), .a_im(ai), .b_re(br), .b_im(bi),
        .out_valid(cov), .out_ready(1'b1), .out_op(coop), .out_user(cou), .out_last(col),
        .out_a_re(oar), .out_a_im(oai), .out_b_re(obr), .out_b_im(obi), .out_ovf(covf));
endmodule

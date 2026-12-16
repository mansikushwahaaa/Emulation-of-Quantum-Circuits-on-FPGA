`timescale 1ns / 1ps
// ============================================================================
// qsv_engine.v  -  Programmable state-vector quantum-circuit emulator
// ----------------------------------------------------------------------------
// Turns the fixed, hard-wired emulators of the baseline into a processor:
//   * the 2^N complex amplitudes live INSIDE the FPGA (register file), so the
//     I/O count no longer grows with the state size (baseline problem: 128 /
//     192 I/O for one Hadamard stage)
//   * a program of 32-bit instructions (see python/qemu/isa.py) is executed:
//       GATE  op,target,ctrl_mask   any qgate_core opcode, optionally
//                                    controlled by any set of qubits
//                                    (CNOT, CZ, Toffoli, CH, CS, CT, C-U ...)
//       INIT  k                      state <- |k>
//       LOADU idx,value              load generic-U coefficient (RX/RY/RZ/U3)
//       NOP / HALT
//   * every gate streams the 2^(N-1) amplitude pairs through ONE pipelined
//     qgate_core at 1 pair / clock; the amplitude index travels in the TAG
//     so write-back is decoupled from issue (pipeline-depth independent)
//   * control mask: a pair (i0,i1) is processed only if all control qubits
//     are |1> in i0  ->  controlled gates cost nothing extra in hardware
//   * performance counters: cycles, gates executed; sticky overflow; error
// Cycles per GATE instruction = 2^(N-1) + PIPE_STAGES + 4 (fetch/decode/drain)
// Program memory is external (instr_addr -> instr_data, combinational or
// 1-cycle synchronous read both work).
// ============================================================================
module qsv_engine #(
    parameter N_QUBITS         = 4,
    parameter WIDTH            = 16,
    parameter FRAC_BITS        = 14,
    parameter PIPE_STAGES      = 3,
    parameter ROUND_MODE       = 0,
    parameter SATURATE         = 1,
    parameter ENABLE_GENERIC_U = 1,
    parameter PC_W             = 8
)(
    input  wire                         clk,
    input  wire                         rst,
    input  wire                         start,
    output reg                          busy,
    output reg                          done,
    output reg                          error,
    // program memory
    output wire [PC_W-1:0]              instr_addr,
    input  wire [31:0]                  instr_data,
    // state read-out
    input  wire [N_QUBITS-1:0]          rd_addr,
    output wire signed [WIDTH-1:0]      rd_re,
    output wire signed [WIDTH-1:0]      rd_im,
    output wire [(1<<N_QUBITS)*WIDTH-1:0] state_re_flat,
    output wire [(1<<N_QUBITS)*WIDTH-1:0] state_im_flat,
    // status / performance
    output reg                          ovf_sticky,
    output reg  [31:0]                  cycle_count,
    output reg  [15:0]                  gate_count,
    output wire [PC_W-1:0]              pc_out
);
    `include "qgate_defs.vh"
    localparam N   = N_QUBITS;
    localparam DIM = 1 << N;
    localparam W   = WIDTH;
    localparam [3:0] T_GATE = 4'd0, T_INIT = 4'd1, T_HALT = 4'd2, T_NOP = 4'd3, T_LOADU = 4'd4;
    localparam [2:0] S_IDLE = 3'd0, S_FETCH = 3'd1, S_WAIT = 3'd2, S_DECODE = 3'd3,
                     S_ISSUE = 3'd4, S_DRAIN = 3'd5;
    localparam signed [W-1:0] ONE = (1 << FRAC_BITS);

    reg  [2:0]       st;
    reg  [PC_W-1:0]  pc;
    reg  [31:0]      ir;
    reg  [3:0]       g_op;
    reg  [3:0]       g_t;
    reg  [N-1:0]     g_mask;
    reg  [N-1:0]     pidx;
    reg  [7:0]       inflight;
    reg  signed [W-1:0] sre [0:DIM-1];
    reg  signed [W-1:0] sim [0:DIM-1];
    reg  [W-1:0]     ucoef [0:7];

    assign instr_addr = pc;
    assign pc_out     = pc;

    // ------------------------------------------------------------ pair index
    wire [N-1:0] low_mask = ({{(N-1){1'b0}}, 1'b1} << g_t) - 1'b1;
    wire [N-1:0] i0       = ((pidx & ~low_mask) << 1) | (pidx & low_mask);
    wire [N-1:0] i1       = i0 | ({{(N-1){1'b0}}, 1'b1} << g_t);
    wire         ctrl_ok  = ((i0 & g_mask) == g_mask);

    // ------------------------------------------------------------- the core
    wire              core_in_valid = (st == S_ISSUE) && ctrl_ok;
    wire              core_in_ready;
    wire              core_out_valid;
    wire [N-1:0]      core_out_tag;
    wire signed [W-1:0] oar, oai, obr, obi;
    wire              core_ovf;
    wire [8*W-1:0]    u_bus = {ucoef[7], ucoef[6], ucoef[5], ucoef[4],
                               ucoef[3], ucoef[2], ucoef[1], ucoef[0]};

    qgate_core #(
        .WIDTH(W), .FRAC_BITS(FRAC_BITS), .PIPE_STAGES(PIPE_STAGES),
        .ROUND_MODE(ROUND_MODE), .SATURATE(SATURATE),
        .ENABLE_GENERIC_U(ENABLE_GENERIC_U), .TAG_W(N)
    ) u_gate (
        .clk(clk), .rst(rst),
        .in_valid(core_in_valid), .in_ready(core_in_ready),
        .in_op(g_op), .in_tag(i0),
        .a_re(sre[i0]), .a_im(sim[i0]), .b_re(sre[i1]), .b_im(sim[i1]),
        .u_coef(u_bus),
        .out_valid(core_out_valid), .out_ready(1'b1),
        .out_op(), .out_tag(core_out_tag),
        .out_a_re(oar), .out_a_im(oai), .out_b_re(obr), .out_b_im(obi),
        .out_ovf(core_ovf)
    );

    wire         fire_in  = core_in_valid & core_in_ready;
    wire         fire_out = core_out_valid;
    wire [N-1:0] wb_i0    = core_out_tag;
    wire [N-1:0] wb_i1    = core_out_tag | ({{(N-1){1'b0}}, 1'b1} << g_t);
    wire         last_pair = (pidx == DIM/2 - 1);

    // ------------------------------------------------------------- decode
    wire [3:0] d_type = ir[31:28];
    wire [3:0] d_op   = ir[3:0];
    wire [3:0] d_t    = ir[7:4];
    wire [7:0] d_mask = ir[15:8];
    wire       d_bad_gate = (d_t >= N) || ((d_mask & (8'd1 << d_t)) != 8'd0) || ((d_mask >> N) != 0);

    integer k;
    always @(posedge clk) begin
        if (rst) begin
            st <= S_IDLE; pc <= 0; ir <= 0; busy <= 0; done <= 0; error <= 0;
            g_op <= 0; g_t <= 0; g_mask <= 0; pidx <= 0; inflight <= 0;
            ovf_sticky <= 0; cycle_count <= 0; gate_count <= 0;
            for (k = 0; k < DIM; k = k + 1) begin sre[k] <= 0; sim[k] <= 0; end
            sre[0] <= ONE;
            for (k = 0; k < 8; k = k + 1) ucoef[k] <= 0;
            ucoef[0] <= ONE; ucoef[6] <= ONE;
        end else begin
            // ---------------- write-back of finished pairs (any state) ------
            if (fire_out) begin
                sre[wb_i0] <= oar; sim[wb_i0] <= oai;
                sre[wb_i1] <= obr; sim[wb_i1] <= obi;
                if (core_ovf) ovf_sticky <= 1'b1;
            end
            inflight <= inflight + (fire_in ? 8'd1 : 8'd0) - (fire_out ? 8'd1 : 8'd0);
            if (busy) cycle_count <= cycle_count + 1;

            case (st)
                S_IDLE: if (start) begin
                    pc <= 0; busy <= 1; done <= 0; error <= 0; ovf_sticky <= 0;
                    cycle_count <= 0; gate_count <= 0;
                    st <= S_FETCH;
                end
                S_FETCH: st <= S_WAIT;
                S_WAIT: begin ir <= instr_data; st <= S_DECODE; end
                S_DECODE: begin
                    case (d_type)
                        T_GATE: begin
                            if (d_bad_gate) begin
                                error <= 1; done <= 1; busy <= 0; st <= S_IDLE;
                            end else begin
                                g_op <= d_op; g_t <= d_t; g_mask <= d_mask[N-1:0];
                                pidx <= 0; gate_count <= gate_count + 1;
                                st <= S_ISSUE;
                            end
                        end
                        T_INIT: begin
                            for (k = 0; k < DIM; k = k + 1) begin sre[k] <= 0; sim[k] <= 0; end
                            sre[ir[N-1:0]] <= ONE;
                            pc <= pc + 1; st <= S_FETCH;
                        end
                        T_LOADU: begin
                            ucoef[ir[26:24]] <= ir[W-1:0];
                            pc <= pc + 1; st <= S_FETCH;
                        end
                        T_HALT: begin done <= 1; busy <= 0; st <= S_IDLE; end
                        default: begin                     // NOP / reserved
                            pc <= pc + 1; st <= S_FETCH;
                        end
                    endcase
                end
                S_ISSUE: if (!ctrl_ok || core_in_ready) begin
                    if (last_pair) st <= S_DRAIN;
                    else           pidx <= pidx + 1;
                end
                S_DRAIN: if (inflight == 0 && !fire_out) begin
                    pc <= pc + 1; st <= S_FETCH;
                end
                default: st <= S_IDLE;
            endcase
        end
    end

    // ------------------------------------------------------------ read-out
    assign rd_re = sre[rd_addr];
    assign rd_im = sim[rd_addr];
    genvar gk;
    generate
        for (gk = 0; gk < DIM; gk = gk + 1) begin : g_flat
            assign state_re_flat[gk*W +: W] = sre[gk];
            assign state_im_flat[gk*W +: W] = sim[gk];
        end
    endgenerate
endmodule

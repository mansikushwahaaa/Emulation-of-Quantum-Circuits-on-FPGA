`timescale 1ns / 1ps
// ============================================================================
// hadamard_unit_axi.v  -  "Hadamard Unit" v2.0 : packaged Vivado IP top level
//                         VLNV pccoe.edu:hstp1:hadamard_unit:2.0
//
// Two operating modes sharing ONE butterfly core (hadamard_core):
//
//  MODE 0  PAIR  : streaming butterfly. Every AXI4-Stream beat is one
//                  amplitude pair, the result beat leaves PIPE_STAGES clocks
//                  later (1 pair / clock).
//      s_axis_tdata = {b_im, b_re, a_im, a_re}           (4*WIDTH bits)
//      s_axis_tuser = op[2:0]   (used when CTRL.OP_SRC = 1, else CTRL.OP)
//      m_axis_tdata = {out_b_im, out_b_re, out_a_im, out_a_re}
//      m_axis_tuser = {4'b0, ovf, op[2:0]}
//      tlast is passed through.
//
//  MODE 1  TRANSFORM : Hadamard on a qubit subset / Walsh-Hadamard transform
//                  of a 2^n vector (hadamard_wht_ctrl). Send 2^n beats with
//                  tdata[2W-1:0] = {im, re}; after the transform 2^n beats
//                  come back, tlast on the last one, m_axis_tuser = index.
//
// AXI4-Lite register map (32-bit registers, byte addresses)
//   0x00 ID         RO 0x4844_0200  ("HD", version 2.00)
//   0x04 CONFIG     RO [7:0] WIDTH [15:8] FRAC_BITS [17:16] PIPE_STAGES
//                      [19:18] ROUND_MODE [20] SATURATE [21] MULT_STYLE
//                      [22] ENABLE_WHT [27:24] MAX_QUBITS
//   0x08 CTRL       RW [0] MODE (0 pair, 1 transform) [3:1] OP (pair mode)
//                      [4] OP_SRC (1 = take op from TUSER) [5] IRQ_EN
//                      [8] CLEAR counters/sticky flags (self-clearing)
//   0x0C STATUS     RO [0] busy  [1] overflow (sticky)  [2] active mode
//                      [3] transform done (sticky, write 1 to clear)
//                      [4] s_axis_tready [5] m_axis_tvalid
//   0x10 WHT_CFG    RW [3:0] n qubits  [5:4] norm (0 SCALED 1 EXACT 2 RAW
//                      3 MEAN)  [31:16] qubit mask (bit q -> H on qubit q)
//   0x14 BEATS_IN   RO accepted input beats
//   0x18 BEATS_OUT  RO delivered output beats
//   0x1C OVF_COUNT  RO butterflies that overflowed (saturated)
//   0x20 WHT_CYCLES RO compute cycles of the last transform
//   0x24 WHT_COUNT  RO transforms completed
//   0x28 INV_SQRT2  RO 1/sqrt2 constant in use
// A MODE change takes effect only when the unit is idle (nothing in flight).
// irq = STATUS.done & CTRL.IRQ_EN (level).
// ============================================================================
module hadamard_unit_axi #(
    parameter integer WIDTH         = 16,
    parameter integer FRAC_BITS     = 14,
    parameter integer PIPE_STAGES   = 3,
    parameter integer ROUND_MODE    = 2,
    parameter integer SATURATE      = 1,
    parameter integer MULT_STYLE    = 0,
    parameter integer ENABLE_WHT    = 1,
    parameter integer MAX_QUBITS    = 5,
    parameter integer INV_SQRT2_OVR = 0,
    parameter integer C_S_AXI_ADDR_WIDTH = 6
)(
    input  wire                 aclk,
    input  wire                 aresetn,
    // AXI4-Stream slave
    input  wire [4*WIDTH-1:0]   s_axis_tdata,
    input  wire [2:0]           s_axis_tuser,
    input  wire                 s_axis_tlast,
    input  wire                 s_axis_tvalid,
    output wire                 s_axis_tready,
    // AXI4-Stream master
    output wire [4*WIDTH-1:0]   m_axis_tdata,
    output wire [7:0]           m_axis_tuser,
    output wire                 m_axis_tlast,
    output wire                 m_axis_tvalid,
    input  wire                 m_axis_tready,
    // AXI4-Lite slave
    input  wire [C_S_AXI_ADDR_WIDTH-1:0] s_axi_awaddr,
    input  wire [2:0]           s_axi_awprot,
    input  wire                 s_axi_awvalid,
    output wire                 s_axi_awready,
    input  wire [31:0]          s_axi_wdata,
    input  wire [3:0]           s_axi_wstrb,
    input  wire                 s_axi_wvalid,
    output wire                 s_axi_wready,
    output wire [1:0]           s_axi_bresp,
    output reg                  s_axi_bvalid,
    input  wire                 s_axi_bready,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0] s_axi_araddr,
    input  wire [2:0]           s_axi_arprot,
    input  wire                 s_axi_arvalid,
    output wire                 s_axi_arready,
    output reg  [31:0]          s_axi_rdata,
    output wire [1:0]           s_axi_rresp,
    output reg                  s_axi_rvalid,
    input  wire                 s_axi_rready,
    // interrupt (transform done)
    output wire                 irq
);
    localparam integer W  = WIDTH;
    localparam integer QW = MAX_QUBITS;

    function [63:0] inv_sqrt2_q;     // same function as hadamard_core
        input integer frac;
        reg [127:0] num, res, bitv;
        integer i;
        begin
            num = 128'd1 << (2*frac + 1); res = 128'd0; bitv = 128'd1 << 126;
            for (i = 0; i < 64; i = i + 1) begin
                if (num >= res + bitv) begin num = num - (res + bitv); res = (res >> 1) + bitv; end
                else res = res >> 1;
                bitv = bitv >> 2;
            end
            inv_sqrt2_q = (res + 1) >> 1;
        end
    endfunction
    localparam [63:0] K64 = (INV_SQRT2_OVR != 0) ? INV_SQRT2_OVR : inv_sqrt2_q(FRAC_BITS);

    localparam [31:0] ID_VALUE = 32'h4844_0200;
    localparam [7:0]  CW  = WIDTH,       CF  = FRAC_BITS;
    localparam [1:0]  CP  = PIPE_STAGES, CR  = ROUND_MODE;
    localparam [0:0]  CS  = (SATURATE != 0), CM = (MULT_STYLE != 0), CE = (ENABLE_WHT != 0);
    localparam [3:0]  CQ  = MAX_QUBITS;
    localparam [31:0] CONFIG_VALUE = {4'd0, CQ, 1'b0, CE, CM, CS, CR, CP, CF, CW};

    wire rst_n = aresetn;

    // ------------------------------------------------------------ registers
    reg         ctrl_mode, ctrl_opsrc, ctrl_irqen;
    reg  [2:0]  ctrl_op;
    reg  [3:0]  cfg_nq;
    reg  [1:0]  cfg_norm;
    reg  [15:0] cfg_mask;
    reg         mode;               // active mode
    reg         ovf_sticky, done_sticky;
    reg  [31:0] cnt_in, cnt_out, cnt_ovf;

    // ------------------------------------------------------------ core
    wire            c_iv, c_ir, c_ov, c_or, c_il, c_ol;
    wire [2:0]      c_iop, c_oop;
    wire [QW-1:0]   c_iu, c_ou;
    wire [W-1:0]    c_ar, c_ai, c_br, c_bi, c_oar, c_oai, c_obr, c_obi;
    wire            c_ovf;

    // transform controller (optional)
    wire            e_sready, e_mvalid, e_mlast, e_busy, e_done, e_ovf;
    wire [W-1:0]    e_mre, e_mim;
    wire [QW-1:0]   e_midx;
    wire [31:0]     e_cycles, e_count;
    wire            e_civ;
    wire [2:0]      e_cop;
    wire [QW-1:0]   e_cu;
    wire [W-1:0]    e_ar, e_ai, e_br, e_bi;

    generate
        if (ENABLE_WHT != 0) begin : g_wht
            hadamard_wht_ctrl #(.WIDTH(W), .MAX_QUBITS(QW)) u_wht (
                .clk(aclk), .rst_n(rst_n),
                .cfg_nq(cfg_nq), .cfg_mask(cfg_mask[QW-1:0]), .cfg_norm(cfg_norm),
                .s_valid(s_axis_tvalid & mode), .s_ready(e_sready),
                .s_re(s_axis_tdata[0 +: W]), .s_im(s_axis_tdata[W +: W]),
                .m_valid(e_mvalid), .m_ready(m_axis_tready & mode),
                .m_re(e_mre), .m_im(e_mim), .m_last(e_mlast), .m_index(e_midx),
                .c_in_valid(e_civ), .c_in_ready(c_ir & mode), .c_in_op(e_cop), .c_in_user(e_cu),
                .c_a_re(e_ar), .c_a_im(e_ai), .c_b_re(e_br), .c_b_im(e_bi),
                .c_out_valid(c_ov & mode), .c_out_user(c_ou),
                .c_o_a_re(c_oar), .c_o_a_im(c_oai), .c_o_b_re(c_obr), .c_o_b_im(c_obi),
                .c_out_ovf(c_ovf),
                .busy(e_busy), .done(e_done), .ovf(e_ovf), .cycles(e_cycles), .n_transforms(e_count));
        end else begin : g_nowht
            assign e_sready = 1'b0; assign e_mvalid = 1'b0; assign e_mlast = 1'b0;
            assign e_busy = 1'b0;   assign e_done = 1'b0;   assign e_ovf = 1'b0;
            assign e_mre = 0; assign e_mim = 0; assign e_midx = 0;
            assign e_cycles = 0; assign e_count = 0;
            assign e_civ = 1'b0; assign e_cop = 3'd0; assign e_cu = 0;
            assign e_ar = 0; assign e_ai = 0; assign e_br = 0; assign e_bi = 0;
        end
    endgenerate

    // core input multiplexer: pair stream (mode 0) or transform engine (mode 1)
    wire [2:0] pair_op = ctrl_opsrc ? s_axis_tuser : ctrl_op;
    assign c_iv  = mode ? e_civ : s_axis_tvalid;
    assign c_iop = mode ? e_cop : pair_op;
    assign c_iu  = mode ? e_cu  : {QW{1'b0}};
    assign c_il  = mode ? 1'b0  : s_axis_tlast;
    assign c_ar  = mode ? e_ar  : s_axis_tdata[0*W +: W];
    assign c_ai  = mode ? e_ai  : s_axis_tdata[1*W +: W];
    assign c_br  = mode ? e_br  : s_axis_tdata[2*W +: W];
    assign c_bi  = mode ? e_bi  : s_axis_tdata[3*W +: W];
    assign c_or  = mode ? 1'b1  : m_axis_tready;

    hadamard_core #(.WIDTH(W), .FRAC_BITS(FRAC_BITS), .LANES(1), .PIPE_STAGES(PIPE_STAGES),
        .ROUND_MODE(ROUND_MODE), .SATURATE(SATURATE), .MULT_STYLE(MULT_STYLE),
        .USER_W(QW), .INV_SQRT2_OVR(INV_SQRT2_OVR)) u_core (
        .clk(aclk), .rst_n(rst_n),
        .in_valid(c_iv), .in_ready(c_ir), .in_op(c_iop), .in_user(c_iu), .in_last(c_il),
        .a_re(c_ar), .a_im(c_ai), .b_re(c_br), .b_im(c_bi),
        .out_valid(c_ov), .out_ready(c_or), .out_op(c_oop), .out_user(c_ou), .out_last(c_ol),
        .out_a_re(c_oar), .out_a_im(c_oai), .out_b_re(c_obr), .out_b_im(c_obi), .out_ovf(c_ovf));

    // ------------------------------------------------------------ streams
    assign s_axis_tready = mode ? e_sready : c_ir;
    assign m_axis_tvalid = mode ? e_mvalid : c_ov;
    assign m_axis_tlast  = mode ? e_mlast  : c_ol;
    assign m_axis_tdata  = mode ? {{(2*W){1'b0}}, e_mim, e_mre} : {c_obi, c_obr, c_oai, c_oar};
    wire [7:0] idx8 = e_midx;
    assign m_axis_tuser  = mode ? idx8 : {4'd0, c_ovf, c_oop};

    wire in_fire  = s_axis_tvalid & s_axis_tready;
    wire out_fire = m_axis_tvalid & m_axis_tready;

    // pair beats in flight -> safe mode switching
    reg [15:0] inflight;
    wire busy = mode ? e_busy : (inflight != 0);
    assign irq = done_sticky & ctrl_irqen;

    // ------------------------------------------------------------ AXI4-Lite
    wire wr_fire = s_axi_awvalid & s_axi_wvalid & ~s_axi_bvalid;
    wire rd_fire = s_axi_arvalid & ~s_axi_rvalid;
    assign s_axi_awready = wr_fire;
    assign s_axi_wready  = wr_fire;
    assign s_axi_arready = rd_fire;
    assign s_axi_bresp   = 2'b00;
    assign s_axi_rresp   = 2'b00;
    wire [C_S_AXI_ADDR_WIDTH-3:0] waddr = s_axi_awaddr[C_S_AXI_ADDR_WIDTH-1:2];
    wire [C_S_AXI_ADDR_WIDTH-3:0] raddr = s_axi_araddr[C_S_AXI_ADDR_WIDTH-1:2];
    wire clr_req  = wr_fire && (waddr == 2) && s_axi_wstrb[1] && s_axi_wdata[8];
    wire done_w1c = wr_fire && (waddr == 3) && s_axi_wstrb[0] && s_axi_wdata[3];

    always @(posedge aclk) begin
        if (!rst_n) begin
            s_axi_bvalid <= 1'b0;
            ctrl_mode <= 1'b0; ctrl_op <= 3'd0; ctrl_opsrc <= 1'b0; ctrl_irqen <= 1'b0;
            cfg_nq <= 4'd1; cfg_norm <= 2'd0; cfg_mask <= 16'hFFFF;
        end else begin
            if (wr_fire) begin
                s_axi_bvalid <= 1'b1;
                case (waddr)
                    2: if (s_axi_wstrb[0]) begin
                           ctrl_mode  <= s_axi_wdata[0] & CE;
                           ctrl_op    <= s_axi_wdata[3:1];
                           ctrl_opsrc <= s_axi_wdata[4];
                           ctrl_irqen <= s_axi_wdata[5];
                       end
                    4: begin
                           if (s_axi_wstrb[0]) begin cfg_nq <= s_axi_wdata[3:0]; cfg_norm <= s_axi_wdata[5:4]; end
                           if (s_axi_wstrb[2]) cfg_mask[7:0]  <= s_axi_wdata[23:16];
                           if (s_axi_wstrb[3]) cfg_mask[15:8] <= s_axi_wdata[31:24];
                       end
                    default: ;
                endcase
            end else if (s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end
        end
    end

    // mode switch, counters, sticky flags
    always @(posedge aclk) begin
        if (!rst_n) begin
            mode <= 1'b0; inflight <= 0; ovf_sticky <= 1'b0; done_sticky <= 1'b0;
            cnt_in <= 0; cnt_out <= 0; cnt_ovf <= 0;
        end else begin
            if (!busy && !s_axis_tvalid) mode <= ctrl_mode;
            if (!mode) inflight <= inflight + (c_iv & c_ir) - (c_ov & c_or);
            if (clr_req) begin
                cnt_in <= 0; cnt_out <= 0; cnt_ovf <= 0; ovf_sticky <= 1'b0; done_sticky <= 1'b0;
            end else begin
                if (in_fire)  cnt_in  <= cnt_in + 1;
                if (out_fire) cnt_out <= cnt_out + 1;
                if (!mode && out_fire && c_ovf) begin cnt_ovf <= cnt_ovf + 1; ovf_sticky <= 1'b1; end
                if (mode && c_ov && c_ovf)      begin cnt_ovf <= cnt_ovf + 1; ovf_sticky <= 1'b1; end
                if (e_done)        done_sticky <= 1'b1;
                else if (done_w1c) done_sticky <= 1'b0;
            end
        end
    end

    always @(posedge aclk) begin
        if (!rst_n) begin
            s_axi_rvalid <= 1'b0; s_axi_rdata <= 32'd0;
        end else if (rd_fire) begin
            s_axi_rvalid <= 1'b1;
            case (raddr)
                0:  s_axi_rdata <= ID_VALUE;
                1:  s_axi_rdata <= CONFIG_VALUE;
                2:  s_axi_rdata <= {26'd0, ctrl_irqen, ctrl_opsrc, ctrl_op, ctrl_mode};
                3:  s_axi_rdata <= {26'd0, m_axis_tvalid, s_axis_tready, done_sticky, mode, ovf_sticky, busy};
                4:  s_axi_rdata <= {cfg_mask, 10'd0, cfg_norm, cfg_nq};
                5:  s_axi_rdata <= cnt_in;
                6:  s_axi_rdata <= cnt_out;
                7:  s_axi_rdata <= cnt_ovf;
                8:  s_axi_rdata <= e_cycles;
                9:  s_axi_rdata <= e_count;
                10: s_axi_rdata <= K64[31:0];
                default: s_axi_rdata <= 32'd0;
            endcase
        end else if (s_axi_rready) begin
            s_axi_rvalid <= 1'b0;
        end
    end
endmodule

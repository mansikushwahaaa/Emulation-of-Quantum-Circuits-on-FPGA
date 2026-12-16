`timescale 1ns / 1ps
// ============================================================================
// qgate_axis.v  -  "QGate Unit" v2.0 : packaged Vivado IP top level
// ----------------------------------------------------------------------------
// Wraps qgate_core with industry-standard interfaces so it can be dropped into
// any IP-Integrator block design (MicroBlaze / Zynq / DMA / custom engines):
//
//   s_axis  (AXI4-Stream in)  tdata = {b_im, b_re, a_im, a_re}   4*WIDTH bits
//                             tuser = {tag[TAG_W-1:0], opcode[3:0]}
//                             tlast passed through (marks end of a gate layer)
//   m_axis  (AXI4-Stream out) tdata = {out_b_im, out_b_re, out_a_im, out_a_re}
//                             tuser = {ovf, opcode[3:0], tag[TAG_W-1:0]}
//   s_axi   (AXI4-Lite)       control / status / generic-U coefficients
//
// AXI4-Lite register map (byte addresses, 32-bit registers)
//   0x00 ID        RO  0x51470200  ("QG", version 2.00)
//   0x04 CONFIG    RO  [7:0] WIDTH [15:8] FRAC_BITS [19:16] PIPE_STAGES
//                      [21:20] ROUND_MODE [22] SATURATE [23] GENERIC_U
//                      [31:24] TAG_W
//   0x08 CTRL      RW  [0] opcode override enable  [7:4] override opcode
//                      [8] clear counters + sticky overflow (self-clearing)
//   0x0C STATUS    RO  [0] sticky overflow  [1] m_axis_tvalid  [2] s_axis_tready
//   0x10 BEATS_IN  RO  accepted input beats
//   0x14 BEATS_OUT RO  delivered output beats
//   0x18 OVF_COUNT RO  output beats flagged with overflow
//   0x1C INV_SQRT2 RO  1/sqrt(2) constant in use (sign-extended)
//   0x20..0x3C U00re,U00im,U01re,U01im,U10re,U10im,U11re,U11im  RW
//                      generic unitary for opcode 15 (Q2.F, reset = identity)
// ============================================================================
module qgate_axis #(
    parameter WIDTH            = 16,
    parameter FRAC_BITS        = 14,
    parameter PIPE_STAGES      = 3,
    parameter ROUND_MODE       = 0,
    parameter SATURATE         = 1,
    parameter ENABLE_GENERIC_U = 1,
    parameter TAG_W            = 8,
    parameter INV_SQRT2_OVR    = 0,
    parameter C_S_AXI_ADDR_WIDTH = 7
)(
    input  wire                     aclk,
    input  wire                     aresetn,
    // AXI4-Stream slave
    input  wire [4*WIDTH-1:0]       s_axis_tdata,
    input  wire [TAG_W+3:0]         s_axis_tuser,
    input  wire                     s_axis_tlast,
    input  wire                     s_axis_tvalid,
    output wire                     s_axis_tready,
    // AXI4-Stream master
    output wire [4*WIDTH-1:0]       m_axis_tdata,
    output wire [TAG_W+4:0]         m_axis_tuser,
    output wire                     m_axis_tlast,
    output wire                     m_axis_tvalid,
    input  wire                     m_axis_tready,
    // AXI4-Lite slave
    input  wire [C_S_AXI_ADDR_WIDTH-1:0] s_axi_awaddr,
    input  wire [2:0]               s_axi_awprot,
    input  wire                     s_axi_awvalid,
    output wire                     s_axi_awready,
    input  wire [31:0]              s_axi_wdata,
    input  wire [3:0]               s_axi_wstrb,
    input  wire                     s_axi_wvalid,
    output wire                     s_axi_wready,
    output wire [1:0]               s_axi_bresp,
    output reg                      s_axi_bvalid,
    input  wire                     s_axi_bready,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0] s_axi_araddr,
    input  wire [2:0]               s_axi_arprot,
    input  wire                     s_axi_arvalid,
    output wire                     s_axi_arready,
    output reg  [31:0]              s_axi_rdata,
    output wire [1:0]               s_axi_rresp,
    output reg                      s_axi_rvalid,
    input  wire                     s_axi_rready
);
    `include "qgate_defs.vh"
    localparam W = WIDTH;
    localparam [63:0] INV_CALC = qf_inv_sqrt2(FRAC_BITS);
    localparam signed [W-1:0] K_INV = (INV_SQRT2_OVR != 0) ? INV_SQRT2_OVR : INV_CALC;
    localparam [31:0] ID_VALUE = 32'h5147_0200;
    localparam [7:0] CF_W = WIDTH, CF_F = FRAC_BITS, CF_T = TAG_W;
    localparam [3:0] CF_P = PIPE_STAGES;
    localparam [1:0] CF_R = ROUND_MODE;
    localparam       CF_S = (SATURATE != 0) ? 1'b1 : 1'b0;
    localparam       CF_G = (ENABLE_GENERIC_U != 0) ? 1'b1 : 1'b0;
    localparam [31:0] CONFIG_VALUE = {CF_T, CF_G, CF_S, CF_R, CF_P, CF_F, CF_W};

    wire rst = ~aresetn;

    // ------------------------------------------------------ control registers
    reg        ovr_en;
    reg [3:0]  ovr_op;
    reg        ovf_sticky;
    reg [31:0] cnt_in, cnt_out, cnt_ovf;
    reg [W-1:0] ureg [0:7];

    // ------------------------------------------------------------- the core
    wire [3:0]        in_op   = ovr_en ? ovr_op : s_axis_tuser[3:0];
    wire [TAG_W:0]    in_tag  = {s_axis_tlast, s_axis_tuser[TAG_W+3:4]};
    wire [TAG_W:0]    out_tag;
    wire [3:0]        out_op;
    wire              out_ovf;
    wire [8*W-1:0]    u_bus = {ureg[7], ureg[6], ureg[5], ureg[4], ureg[3], ureg[2], ureg[1], ureg[0]};
    wire signed [W-1:0] oar, oai, obr, obi;

    qgate_core #(
        .WIDTH(W), .FRAC_BITS(FRAC_BITS), .PIPE_STAGES(PIPE_STAGES),
        .ROUND_MODE(ROUND_MODE), .SATURATE(SATURATE),
        .ENABLE_GENERIC_U(ENABLE_GENERIC_U), .TAG_W(TAG_W + 1),
        .INV_SQRT2_OVR(INV_SQRT2_OVR)
    ) u_core (
        .clk(aclk), .rst(rst),
        .in_valid(s_axis_tvalid), .in_ready(s_axis_tready),
        .in_op(in_op), .in_tag(in_tag),
        .a_re(s_axis_tdata[0*W +: W]), .a_im(s_axis_tdata[1*W +: W]),
        .b_re(s_axis_tdata[2*W +: W]), .b_im(s_axis_tdata[3*W +: W]),
        .u_coef(u_bus),
        .out_valid(m_axis_tvalid), .out_ready(m_axis_tready),
        .out_op(out_op), .out_tag(out_tag),
        .out_a_re(oar), .out_a_im(oai), .out_b_re(obr), .out_b_im(obi),
        .out_ovf(out_ovf)
    );

    assign m_axis_tdata = {obi, obr, oai, oar};
    assign m_axis_tuser = {out_ovf, out_op, out_tag[TAG_W-1:0]};
    assign m_axis_tlast = out_tag[TAG_W];

    // -------------------------------------------------------------- AXI-Lite
    wire wr_fire = s_axi_awvalid & s_axi_wvalid & ~s_axi_bvalid;
    wire rd_fire = s_axi_arvalid & ~s_axi_rvalid;
    assign s_axi_awready = wr_fire;
    assign s_axi_wready  = wr_fire;
    assign s_axi_arready = rd_fire;
    assign s_axi_bresp   = 2'b00;
    assign s_axi_rresp   = 2'b00;

    wire [C_S_AXI_ADDR_WIDTH-3:0] waddr = s_axi_awaddr[C_S_AXI_ADDR_WIDTH-1:2];
    wire [C_S_AXI_ADDR_WIDTH-3:0] raddr = s_axi_araddr[C_S_AXI_ADDR_WIDTH-1:2];

    function [31:0] apply_strb;
        input [31:0] old, data;
        input [3:0]  strb;
        integer b;
        begin
            for (b = 0; b < 4; b = b + 1)
                apply_strb[8*b +: 8] = strb[b] ? data[8*b +: 8] : old[8*b +: 8];
        end
    endfunction

    function [31:0] sext;                  // sign-extend a W-bit value
        input [W-1:0] v;
        begin
            sext = {{(32-W){v[W-1]}}, v};
        end
    endfunction

    wire clr_req = wr_fire && (waddr == 2) && s_axi_wstrb[1] && s_axi_wdata[8];
    wire in_fire  = s_axis_tvalid & s_axis_tready;
    wire out_fire = m_axis_tvalid & m_axis_tready;

    integer k;
    always @(posedge aclk) begin
        if (rst) begin
            ovr_en <= 1'b0; ovr_op <= 4'd0;
            for (k = 0; k < 8; k = k + 1) ureg[k] <= {W{1'b0}};
            ureg[0] <= (1 << FRAC_BITS);       // U = identity
            ureg[6] <= (1 << FRAC_BITS);
            s_axi_bvalid <= 1'b0;
        end else begin
            if (wr_fire) begin
                s_axi_bvalid <= 1'b1;
                case (waddr)
                    2: begin
                        if (s_axi_wstrb[0]) begin
                            ovr_en <= s_axi_wdata[0];
                            ovr_op <= s_axi_wdata[7:4];
                        end
                    end
                    default: begin
                        if (waddr >= 8 && waddr <= 15)
                            ureg[waddr - 8] <= apply_strb(sext(ureg[waddr - 8]), s_axi_wdata, s_axi_wstrb);
                    end
                endcase
            end else if (s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end
        end
    end

    // counters / sticky overflow
    always @(posedge aclk) begin
        if (rst || clr_req) begin
            cnt_in <= 0; cnt_out <= 0; cnt_ovf <= 0; ovf_sticky <= 1'b0;
        end else begin
            if (in_fire)  cnt_in <= cnt_in + 1;
            if (out_fire) cnt_out <= cnt_out + 1;
            if (out_fire && out_ovf) begin
                cnt_ovf <= cnt_ovf + 1;
                ovf_sticky <= 1'b1;
            end
        end
    end

    always @(posedge aclk) begin
        if (rst) begin
            s_axi_rvalid <= 1'b0;
            s_axi_rdata  <= 32'd0;
        end else if (rd_fire) begin
            s_axi_rvalid <= 1'b1;
            case (raddr)
                0: s_axi_rdata <= ID_VALUE;
                1: s_axi_rdata <= CONFIG_VALUE;
                2: s_axi_rdata <= {24'd0, ovr_op, 3'd0, ovr_en};
                3: s_axi_rdata <= {29'd0, s_axis_tready, m_axis_tvalid, ovf_sticky};
                4: s_axi_rdata <= cnt_in;
                5: s_axi_rdata <= cnt_out;
                6: s_axi_rdata <= cnt_ovf;
                7: s_axi_rdata <= sext(K_INV);
                default: s_axi_rdata <= (raddr >= 8 && raddr <= 15) ? sext(ureg[raddr - 8]) : 32'd0;
            endcase
        end else if (s_axi_rready) begin
            s_axi_rvalid <= 1'b0;
        end
    end
endmodule

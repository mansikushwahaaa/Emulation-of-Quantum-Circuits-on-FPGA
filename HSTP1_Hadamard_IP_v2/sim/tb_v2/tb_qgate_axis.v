`timescale 1ns / 1ps
// ============================================================================
// tb_qgate_axis.v - verification of the packaged QGate Unit v2.0 (qgate_axis)
//  1. AXI4-Lite: ID / CONFIG / INV_SQRT2 read-back, reset value of U = I
//  2. AXI4-Stream: 1500 golden vectors (fixed gates) with random back-pressure,
//     tag + tlast pass-through, bit-exact data and overflow flag
//  3. Generic U: 60 vectors, U matrix programmed over AXI4-Lite per vector
//  4. Opcode override register (CTRL) forces every beat to H
//  5. Beat / overflow counters and clear
// ============================================================================
module tb_qgate_axis;
    parameter W = 16, F = 14, NVEC = 4000;
    parameter VEC_FILE = "qgate_w16_r0_s1.hex";
    localparam VW = 16*W + 5, TAG_W = 8;

    reg aclk = 0, aresetn = 0;
    always #5 aclk = ~aclk;

    reg  [VW-1:0] vec [0:NVEC-1];
    reg  [4*W-1:0] s_tdata;  reg [TAG_W+3:0] s_tuser; reg s_tlast = 0, s_tvalid = 0;
    wire s_tready;
    wire [4*W-1:0] m_tdata;  wire [TAG_W+4:0] m_tuser; wire m_tlast, m_tvalid;
    reg  m_tready = 1;
    reg  [6:0] awaddr = 0, araddr = 0; reg awvalid = 0, wvalid = 0, bready = 1, arvalid = 0, rready = 1;
    reg  [31:0] wdata = 0; reg [3:0] wstrb = 4'hF;
    wire awready, wready, bvalid, arready, rvalid; wire [1:0] bresp, rresp; wire [31:0] rdata;

    qgate_axis #(.WIDTH(W), .FRAC_BITS(F), .PIPE_STAGES(3), .TAG_W(TAG_W)) dut (
        .aclk(aclk), .aresetn(aresetn),
        .s_axis_tdata(s_tdata), .s_axis_tuser(s_tuser), .s_axis_tlast(s_tlast),
        .s_axis_tvalid(s_tvalid), .s_axis_tready(s_tready),
        .m_axis_tdata(m_tdata), .m_axis_tuser(m_tuser), .m_axis_tlast(m_tlast),
        .m_axis_tvalid(m_tvalid), .m_axis_tready(m_tready),
        .s_axi_awaddr(awaddr), .s_axi_awprot(3'd0), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(wstrb), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_araddr(araddr), .s_axi_arprot(3'd0), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready));

    integer pass = 0, fail = 0, seed = 11;
    task check(input cond, input [8*48-1:0] msg);
        begin
            if (cond) pass = pass + 1;
            else begin fail = fail + 1; $display("FAIL: %0s", msg); end
        end
    endtask

    // ---------------- AXI4-Lite bus functional model -------------------------
    task axil_write(input [6:0] addr, input [31:0] data);
        begin
            @(negedge aclk); awaddr = addr; wdata = data; awvalid = 1; wvalid = 1;
            @(posedge aclk); while (!(awready && wready)) @(posedge aclk);
            @(negedge aclk); awvalid = 0; wvalid = 0;
            while (!bvalid) @(posedge aclk);
            @(posedge aclk);
        end
    endtask
    task axil_read(input [6:0] addr, output [31:0] data);
        begin
            @(negedge aclk); araddr = addr; arvalid = 1;
            @(posedge aclk); while (!arready) @(posedge aclk);
            @(negedge aclk); arvalid = 0;
            while (!rvalid) @(posedge aclk);
            data = rdata;
            @(posedge aclk);
        end
    endtask

    // ---------------- stream scoreboard (expected index queue) ---------------
    integer exp_q [0:8191]; integer q_wr = 0, q_rd = 0, ovf_expected = 0;
    reg force_h = 0;
    always @(posedge aclk) begin
        if (aresetn && m_tvalid && m_tready) begin : sb
            integer k;
            k = exp_q[q_rd]; q_rd = q_rd + 1;
            if (k >= 0) begin
                if (m_tdata === {vec[k][15*W +: W], vec[k][14*W +: W], vec[k][13*W +: W], vec[k][12*W +: W]} &&
                    m_tuser[TAG_W+4] === vec[k][16*W] && m_tuser[TAG_W-1:0] === k[7:0] &&
                    m_tlast === (k % 8 == 7))
                    pass = pass + 1;
                else begin
                    fail = fail + 1;
                    if (fail < 8) $display("FAIL stream vec %0d: tdata %h tuser %h tlast %b", k, m_tdata, m_tuser, m_tlast);
                end
            end else begin   // override check: H on a=1.0,b=0 -> both 11585 (W=16)
                check(m_tdata[W-1:0] == 16'sd11585 && m_tdata[3*W-1:2*W] == 16'sd11585 &&
                      m_tuser[TAG_W+3:TAG_W] == 4'd4, "opcode override");
            end
        end
    end

    task send(input integer k, input integer qtag);
        begin
            @(negedge aclk);
            s_tdata  = {vec[k][3*W +: W], vec[k][2*W +: W], vec[k][1*W +: W], vec[k][0*W +: W]};
            s_tuser  = {k[7:0], vec[k][16*W+1 +: 4]};
            s_tlast  = (k % 8 == 7);
            s_tvalid = 1;
            @(posedge aclk); while (!s_tready) @(posedge aclk);
            exp_q[q_wr] = qtag; q_wr = q_wr + 1;
            if (qtag >= 0 && vec[k][16*W]) ovf_expected = ovf_expected + 1;
            @(negedge aclk); s_tvalid = 0;
        end
    endtask

    integer i, j, n_fixed, n_gen; reg [31:0] r;
    always @(negedge aclk) m_tready = ($random(seed) % 4) != 0;

    initial begin
        $readmemh(VEC_FILE, vec);
        repeat (4) @(posedge aclk); aresetn = 1;

        // 1. register read-back
        axil_read(7'h00, r); check(r == 32'h51470200, "ID register");
        axil_read(7'h04, r); check(r[7:0] == W && r[15:8] == F && r[19:16] == 3 && r[23] == 1, "CONFIG register");
        axil_read(7'h1C, r); check(r == 11585, "INV_SQRT2 register");
        axil_read(7'h20, r); check(r == (1 << F), "U00re reset = 1.0");
        axil_read(7'h38, r); check(r == (1 << F), "U11re reset = 1.0");
        axil_read(7'h24, r); check(r == 0, "U00im reset = 0");

        // 2. fixed gates streamed with back-pressure
        n_fixed = 0;
        for (i = 0; i < NVEC && n_fixed < 1500; i = i + 1)
            if (vec[i][16*W+1 +: 4] != 15) begin send(i, i); n_fixed = n_fixed + 1; end

        // 3. generic U, programmed per vector over AXI-Lite
        n_gen = 0;
        for (i = 0; i < NVEC && n_gen < 60; i = i + 1)
            if (vec[i][16*W+1 +: 4] == 15) begin
                while (q_rd != q_wr) @(posedge aclk);
                for (j = 0; j < 8; j = j + 1)
                    axil_write(7'h20 + 4*j, {{(32-W){vec[i][(4+j)*W + W-1]}}, vec[i][(4+j)*W +: W]});
                send(i, i); n_gen = n_gen + 1;
            end
        while (q_rd != q_wr) @(posedge aclk);

        // 4. opcode override: CTRL = enable | (H << 4); beat carries op X
        axil_write(7'h08, 32'h0000_0041);
        @(negedge aclk);
        s_tdata = {16'sd0, 16'sd0, 16'sd0, 16'sd16384}; s_tuser = {8'd0, 4'd1}; s_tlast = 0; s_tvalid = 1;
        @(posedge aclk); while (!s_tready) @(posedge aclk);
        exp_q[q_wr] = -1; q_wr = q_wr + 1;
        @(negedge aclk); s_tvalid = 0;
        while (q_rd != q_wr) @(posedge aclk);
        axil_write(7'h08, 32'h0);

        // 5. counters
        axil_read(7'h10, r); check(r == n_fixed + n_gen + 1, "BEATS_IN counter");
        axil_read(7'h14, r); check(r == n_fixed + n_gen + 1, "BEATS_OUT counter");
        axil_read(7'h18, r); check(r == ovf_expected, "OVF_COUNT counter");
        axil_read(7'h0C, r); check(r[0] == (ovf_expected != 0), "sticky overflow");
        axil_write(7'h08, 32'h0000_0100);
        axil_read(7'h10, r); check(r == 0, "counter clear");
        axil_read(7'h0C, r); check(r[0] == 0, "sticky clear");

        $display("tb_qgate_axis: fixed=%0d generic=%0d ovf=%0d : %0d PASSED, %0d FAILED",
                 n_fixed, n_gen, ovf_expected, pass, fail);
        if (fail == 0) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
endmodule

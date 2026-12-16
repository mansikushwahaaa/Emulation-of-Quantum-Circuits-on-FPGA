`timescale 1ns / 1ps
// ============================================================================
// tb_hadamard_axi.v - system test of the packaged IP top (hadamard_unit_axi)
//   1. AXI4-Lite: ID, CONFIG, INV_SQRT2, CTRL / WHT_CFG read-back
//   2. PAIR mode, op from TUSER: 4000 golden butterflies with random stalls
//   3. PAIR mode, op from CTRL register (H only vectors)
//   4. switch to TRANSFORM mode: golden transforms incl. WHT_CYCLES, STATUS
//      done flag, irq, write-1-to-clear, WHT_COUNT
//   5. counters BEATS_IN / BEATS_OUT / OVF_COUNT, CLEAR, back to PAIR mode
// Configuration: W=16 F=14 PIPE=3 ROUND=1 SAT=1 MAX_QUBITS=5
// ============================================================================
module tb_hadamard_axi;
    localparam W = 16;
    reg aclk = 0, aresetn = 0;
    always #5 aclk = ~aclk;

    reg  [4*W-1:0] s_tdata = 0;  reg [2:0] s_tuser = 0;  reg s_tlast = 0, s_tvalid = 0;
    wire s_tready;
    wire [4*W-1:0] m_tdata; wire [7:0] m_tuser; wire m_tlast, m_tvalid;
    reg  m_tready = 0;
    reg  [5:0] awaddr = 0, araddr = 0; reg awvalid = 0, wvalid = 0, bready = 1, arvalid = 0, rready = 1;
    reg  [31:0] wdata = 0; reg [3:0] wstrb = 4'hF;
    wire awready, wready, bvalid, arready, rvalid, irq;
    wire [1:0] bresp, rresp; wire [31:0] rdata;

    hadamard_unit_axi #(.WIDTH(16), .FRAC_BITS(14), .PIPE_STAGES(3), .ROUND_MODE(1), .SATURATE(1),
        .MULT_STYLE(0), .ENABLE_WHT(1), .MAX_QUBITS(5)) dut (
        .aclk(aclk), .aresetn(aresetn),
        .s_axis_tdata(s_tdata), .s_axis_tuser(s_tuser), .s_axis_tlast(s_tlast),
        .s_axis_tvalid(s_tvalid), .s_axis_tready(s_tready),
        .m_axis_tdata(m_tdata), .m_axis_tuser(m_tuser), .m_axis_tlast(m_tlast),
        .m_axis_tvalid(m_tvalid), .m_axis_tready(m_tready),
        .s_axi_awaddr(awaddr), .s_axi_awprot(3'd0), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(wstrb), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_araddr(araddr), .s_axi_arprot(3'd0), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready),
        .irq(irq));

    integer errors = 0, checks = 0, seed = 3;
    reg [31:0] rd;

    task axi_write(input [5:0] a, input [31:0] d);
        begin
            @(negedge aclk); awaddr = a; wdata = d; awvalid = 1; wvalid = 1;
            @(posedge aclk); while (!awready) @(posedge aclk);
            #1 awvalid = 0; wvalid = 0;
            @(posedge aclk); while (!bvalid) @(posedge aclk);
        end
    endtask
    task axi_read(input [5:0] a, output [31:0] d);
        begin
            @(negedge aclk); araddr = a; arvalid = 1;
            @(posedge aclk); while (!arready) @(posedge aclk);
            #1 arvalid = 0;
            @(posedge aclk); while (!rvalid) @(posedge aclk);
            d = rdata;
        end
    endtask
    task expect32(input [31:0] got, input [31:0] exp, input [8*20-1:0] what);
        begin
            checks = checks + 1;
            if (got !== exp) begin errors = errors + 1; $display("REG %0s: got %h exp %h", what, got, exp); end
        end
    endtask

    // ---------------------------------------------------- golden data
    reg [319:0] vec [0:4000];
    reg [63:0]  wv  [0:4095];
    integer nvec;
    function [W-1:0] ws(input integer v, input integer s); ws = vec[v][319 - 32*s -: 32]; endfunction

    // pair-mode streaming with random stalls; list of vector indices given by mode
    integer sent, rcv, total, sel_h;
    integer idx_tab [0:4000];
    task run_pairs(input integer n, input integer use_tuser);
        integer k;
        begin
            sent = 0; rcv = 0;
            fork
                begin : drv
                    while (sent < n) begin
                        @(negedge aclk);
                        if (($random(seed) & 3) != 0) begin
                            k = idx_tab[sent];
                            s_tdata = {ws(k,4), ws(k,3), ws(k,2), ws(k,1)};
                            s_tuser = use_tuser ? vec[k][319:288] : 3'd5;   // 5 = garbage when ignored
                            s_tlast = (sent == n - 1); s_tvalid = 1;
                            @(posedge aclk); while (!s_tready) @(posedge aclk);
                            sent = sent + 1;
                            #1 s_tvalid = 0;
                        end
                    end
                end
                begin : snk
                    while (rcv < n) begin
                        @(negedge aclk); m_tready = ($random(seed) % 3) != 0;
                        @(posedge aclk);
                        if (m_tvalid && m_tready) begin
                            k = idx_tab[rcv];
                            checks = checks + 1;
                            if (m_tdata !== {ws(k,8), ws(k,7), ws(k,6), ws(k,5)} || m_tuser[3] !== vec[k][0] ||
                                m_tuser[2:0] !== vec[k][290:288] || m_tlast !== (rcv == n - 1)) begin
                                errors = errors + 1;
                                if (errors < 10) $display("PAIR mismatch %0d (vec %0d)", rcv, k);
                            end
                            rcv = rcv + 1;
                        end
                    end
                    #1 m_tready = 0;
                end
            join
        end
    endtask

    integer p, n, i, base, ntests, ovf_pairs, i2;
    initial begin
        $readmemh("had_w16_r1_s1.hex", vec);
        $readmemh("wht_p3_r1.hex", wv);
        nvec = 4000;
        repeat (4) @(posedge aclk);
        aresetn = 1;
        // ---- 1. registers
        axi_read(6'h00, rd); expect32(rd, 32'h4844_0200, "ID");
        axi_read(6'h04, rd); expect32(rd, {4'd0, 4'd5, 1'b0, 1'b1, 1'b0, 1'b1, 2'd1, 2'd3, 8'd14, 8'd16}, "CONFIG");
        axi_read(6'h28, rd); expect32(rd, 32'd11585, "INV_SQRT2");
        // ---- 2. pair mode, op from TUSER
        axi_write(6'h08, 32'h10);                                // OP_SRC = 1
        axi_read(6'h08, rd); expect32(rd, 32'h10, "CTRL");
        for (i = 0; i < nvec; i = i + 1) idx_tab[i] = i;
        run_pairs(nvec, 1);
        ovf_pairs = 0;
        for (i = 0; i < nvec; i = i + 1) ovf_pairs = ovf_pairs + vec[i][0];
        // ---- 3. pair mode, op from CTRL = H (vectors with op 0 only)
        axi_write(6'h08, 32'h00);
        n = 0;
        for (i = 0; i < nvec; i = i + 1) if (vec[i][290:288] == 0) begin idx_tab[n] = i; n = n + 1; end
        run_pairs(n, 0);
        for (i = 0; i < n; i = i + 1) ovf_pairs = ovf_pairs + vec[idx_tab[i]][0];
        axi_read(6'h14, rd); expect32(rd, nvec + n, "BEATS_IN");
        axi_read(6'h18, rd); expect32(rd, nvec + n, "BEATS_OUT");
        axi_read(6'h1C, rd); expect32(rd, ovf_pairs, "OVF_COUNT");
        axi_read(6'h0C, rd); expect32(rd[2:0], 3'b010 & {3{ovf_pairs != 0}}, "STATUS pair");
        axi_write(6'h08, 32'h100);                               // CLEAR
        axi_read(6'h14, rd); expect32(rd, 0, "BEATS_IN cleared");
        // ---- 4. transform mode: first 12 golden transforms
        axi_write(6'h08, 32'h21);                                // MODE = 1, IRQ_EN
        axi_read(6'h0C, rd); expect32(rd[2], 1'b1, "STATUS mode");
        p = 0; ntests = 0;
        while (wv[p][63:56] == 8'hA5 && ntests < 12) begin
            axi_write(6'h10, {wv[p][47:32], 10'd0, wv[p][25:24], wv[p][51:48]});
            n = 1 << wv[p][55:48]; base = p + 1;
            i = 0;
            while (i < n) begin
                @(negedge aclk);
                s_tdata = {32'd0, wv[base + i][31:0]}; s_tvalid = 1; s_tlast = (i == n - 1);
                @(posedge aclk); while (!s_tready) @(posedge aclk);
                i = i + 1; #1 s_tvalid = 0;
            end
            i = 0;
            while (i < n) begin
                @(negedge aclk); m_tready = $random(seed) & 1;
                @(posedge aclk);
                if (m_tvalid && m_tready) begin
                    checks = checks + 1;
                    if (m_tdata !== {32'd0, wv[base + n + i][31:0]} || m_tuser !== i || m_tlast !== (i == n - 1)) begin
                        errors = errors + 1;
                        if (errors < 10) $display("WHT mismatch test %0d idx %0d: %h exp %h", ntests, i, m_tdata, wv[base+n+i]);
                    end
                    i = i + 1;
                end
            end
            #1 m_tready = 0;
            repeat (2) @(posedge aclk);
            checks = checks + 1;
            if (!irq) begin errors = errors + 1; $display("irq not raised after transform %0d", ntests); end
            axi_read(6'h20, rd); expect32(rd[15:0], wv[p][15:0], "WHT_CYCLES");
            axi_read(6'h0C, rd); expect32(rd[3], 1'b1, "STATUS done");
            axi_write(6'h0C, 32'h8);                              // W1C done
            axi_read(6'h0C, rd); expect32(rd[3], 1'b0, "done cleared");
            ntests = ntests + 1;
            p = base + 2 * n;
        end
        axi_read(6'h24, rd); expect32(rd, ntests, "WHT_COUNT");
        // ---- 5. back to pair mode
        axi_write(6'h08, 32'h10);
        axi_read(6'h0C, rd); expect32(rd[2], 1'b0, "STATUS back to pair");
        for (i = 0; i < 200; i = i + 1) idx_tab[i] = 3000 + i;
        run_pairs(200, 1);
        $display("tb_hadamard_axi: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
    initial begin #50_000_000; $display("TIMEOUT"); $display("RESULT: FAIL"); $finish; end
endmodule

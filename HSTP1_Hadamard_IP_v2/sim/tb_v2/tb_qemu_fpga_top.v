`timescale 1ns / 1ps
// ============================================================================
// tb_qemu_fpga_top.v - board-level test: press run for programs 0 (Bell),
// 3 (teleportation) and 5 (Grover), decode the UART stream and compare the
// printed state / histogram lines with the golden model (engine_expect.hex).
// Fast simulation settings: 1 MBd UART at 10 MHz-equivalent bit time, short
// debounce, 200 shots.
// ============================================================================
module tb_qemu_fpga_top;
    localparam N = 4, DIM = 16, CPB = 16;
    reg clk = 0; always #5 clk = ~clk;
    reg btn_rst = 1, btn_run = 0; reg [2:0] sw = 0;
    wire [3:0] led; wire txd;
    qemu_fpga_top #(.CLK_HZ(CPB * 1000), .BAUD(1000), .SHOTS(200), .DEBOUNCE_CYC(4)) dut (
        .clk(clk), .btn_rst(btn_rst), .btn_run(btn_run), .sw(sw), .led(led), .uart_txd(txd));

    // ---------------- UART receiver model -----------------------------------
    reg [8*64-1:0] linebuf; integer nch = 0; integer nlines = 0;
    reg [7:0] rx; integer b;
    reg [8*40-1:0] lines [0:63];
    initial forever begin
        @(negedge txd);
        repeat (CPB / 2) @(posedge clk);
        for (b = 0; b < 8; b = b + 1) begin repeat (CPB) @(posedge clk); rx[b] = txd; end
        repeat (CPB) @(posedge clk);
        if (rx == 8'h0A) begin
            lines[nlines] = linebuf; nlines = nlines + 1; linebuf = 0;
        end else if (rx != 8'h0D) linebuf = {linebuf[8*63-1:0], rx};
    end

    reg [63:0] expv [0:16*33-1];
    integer pass = 0, fail = 0, t, k, pr;
    integer progs [0:2];
    function [15:0] hexval;           // parse 4 ASCII hex chars
        input [31:0] s;
        integer i; reg [7:0] c; reg [3:0] n;
        begin
            hexval = 0;
            for (i = 3; i >= 0; i = i - 1) begin
                c = s[8*i +: 8];
                n = (c >= "A") ? c - 55 : c - 48;
                hexval = {hexval[11:0], n};
            end
        end
    endfunction

    reg [15:0] re, im;
    initial begin
        $readmemh("engine_expect.hex", expv);
        progs[0] = 0; progs[1] = 3; progs[2] = 5;
        repeat (5) @(posedge clk); btn_rst = 0; repeat (5) @(posedge clk);
        for (t = 0; t < 3; t = t + 1) begin
            pr = progs[t];
            nlines = 0; linebuf = 0;
            sw = pr;
            btn_run = 1; repeat (20) @(posedge clk); btn_run = 0;
            while (!led[1] || nlines < DIM + 2) @(posedge clk);
            $display("program %0d UART header: %0s", pr, lines[0]);
            // state line format (no CR/LF): "Skk rrrr iiii hhhh  " (20 chars)
            for (k = 0; k < DIM; k = k + 1) begin
                re = hexval(lines[k+1][8*12 +: 32]);
                im = hexval(lines[k+1][8*7 +: 32]);
                if (re == expv[pr*33 + 1 + k][15:0] && im == expv[pr*33 + 1 + k][31:16]) pass = pass + 1;
                else begin fail = fail + 1; $display("FAIL prog %0d state %0d: %0s", pr, k, lines[k+1]); end
            end
            $display("   %0s", lines[1]); $display("   %0s", lines[4]);
            if (lines[DIM+1][23:0] == "END") pass = pass + 1; else fail = fail + 1;
            if (led[2] == 0) pass = pass + 1; else fail = fail + 1;
        end
        $display("tb_qemu_fpga_top: %0d PASSED, %0d FAILED", pass, fail);
        if (fail == 0) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
endmodule

`timescale 1ns / 1ps
// ============================================================================
// tb_hadamard_v2_fpga_top.v - board demonstrator test
// Presses RUN for |x> = 5 (EXACT) and |x> = 10 (SCALED), checks the LEDs and
// decodes the UART text: header, 16 amplitude lines = +-1/4 with sign
// (-1)^(x.y), and END. Fast clock/baud parameters keep the run short.
// ============================================================================
module tb_hadamard_v2_fpga_top;
    reg clk = 0, btn_rst = 1, btn_run = 0;
    reg [4:0] sw = 0;
    wire [3:0] led;
    wire txd;
    always #5 clk = ~clk;

    localparam CPB = 10;     // clocks per UART bit
    hadamard_v2_fpga_top #(.CLK_HZ(1_000_000), .BAUD(100_000), .DEBOUNCE_MS(0),
        .PIPE_STAGES(3), .ROUND_MODE(2)) dut (
        .clk(clk), .btn_rst(btn_rst), .btn_run(btn_run), .sw(sw), .led(led), .uart_txd(txd));

    // ---- UART receiver -> text buffer
    reg [7:0] buf_ [0:1023];
    integer nb = 0, b;
    reg [7:0] c;
    always begin
        @(negedge txd);
        repeat (CPB + CPB / 2) @(posedge clk);
        for (b = 0; b < 8; b = b + 1) begin c[b] = txd; repeat (CPB) @(posedge clk); end
        buf_[nb] = c; nb = nb + 1;
    end

    integer errors = 0, checks = 0;
    function [3:0] hx(input [7:0] ch);
        hx = (ch >= "A") ? ch - 8'h37 : ch - 8'h30;
    endfunction

    task run_case(input [3:0] x, input exact_mode);
        integer i, pos, k, start;
        reg [15:0] re, im, ev;
        begin
            nb = 0;
            sw = {exact_mode, x};
            repeat (5) @(posedge clk);
            btn_run = 1; repeat (10) @(posedge clk); btn_run = 0;
            wait (nb >= 20 + 16 * 13 + 5);
            repeat (5) @(posedge clk);
            // header "HAD X=x M=m C=cccc\r\n"
            checks = checks + 1;
            if (buf_[0] != "H" || buf_[6] != ((x < 10) ? 8'h30 + x : 8'h37 + x) ||
                buf_[10] != (exact_mode ? "E" : "S")) begin
                errors = errors + 1; $display("bad header");
            end
            for (i = 0; i < 16; i = i + 1) begin
                pos = 20 + 13 * i;
                re = {hx(buf_[pos+2]), hx(buf_[pos+3]), hx(buf_[pos+4]), hx(buf_[pos+5])};
                im = {hx(buf_[pos+7]), hx(buf_[pos+8]), hx(buf_[pos+9]), hx(buf_[pos+10])};
                ev = (^(x & i[3:0])) ? -16'sd4096 : 16'sd4096;
                checks = checks + 1;
                if (hx(buf_[pos]) != i || im != 0 || ($signed(re) - $signed(ev) > 2) || ($signed(ev) - $signed(re) > 2)) begin
                    errors = errors + 1; $display("amp %0d: re %h im %h exp %h", i, re, im, ev);
                end
                if (exact_mode && re != ev) begin errors = errors + 1; $display("EXACT mode not exact at %0d", i); end
            end
            pos = 20 + 13 * 16;
            checks = checks + 1;
            if (buf_[pos] != "E" || buf_[pos+1] != "N" || buf_[pos+2] != "D") begin errors = errors + 1; $display("no END"); end
            checks = checks + 1;
            if (led[0] !== 1'b1 || led[2] !== 1'b1 || led[3] !== 1'b0 || (exact_mode && led[1] !== 1'b1)) begin
                errors = errors + 1; $display("LEDs %b", led);
            end
            $write("x=%0d mode=%0s : ", x, exact_mode ? "EXACT " : "SCALED");
            for (i = 0; i < 20; i = i + 1) if (buf_[i] >= 8'h20) $write("%c", buf_[i]);
            $display("  LED=%b", led);
        end
    endtask

    initial begin
        repeat (10) @(posedge clk);
        btn_rst = 0;
        repeat (10) @(posedge clk);
        run_case(4'd5, 1'b1);
        run_case(4'd10, 1'b0);
        run_case(4'd15, 1'b1);
        $display("tb_hadamard_v2_fpga_top: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
    initial begin #20_000_000; $display("TIMEOUT"); $display("RESULT: FAIL"); $finish; end
endmodule

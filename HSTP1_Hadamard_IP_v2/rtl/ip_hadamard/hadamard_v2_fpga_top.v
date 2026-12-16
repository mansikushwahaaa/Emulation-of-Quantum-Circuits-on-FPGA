`timescale 1ns / 1ps
// ============================================================================
// hadamard_v2_fpga_top.v - board demonstrator of the Hadamard IP v2.0
// (successor of the submitted hadamard_fpga_top.v: same idea - switches pick
//  the input basis state, LEDs show the result - but on 4 qubits, pipelined,
//  self-checking, and with the full result printed over UART)
//
//   sw[3:0]  basis state |x>  (4 qubits)
//   sw[4]    normalisation   0 = SCALED (1/sqrt2 every pass, like v1.0)
//                            1 = EXACT  (SUMDIFF/HALF pairs, no constant)
//   btn_run  compute  H(x)H(x)H(x)H |x>  = 1/4 * sum_y (-1)^(x.y) |y>
//   btn_rst  reset
//   led[0]   done
//   led[1]   EXACT result: all 16 amplitudes are exactly +-1/4 (0x1000)
//   led[2]   sign pattern (-1)^(x.y) correct (within 2 LSB)
//   led[3]   overflow
//   uart_txd 115200 8N1:  "HAD X=x M=S|E C=cccc"  then 16 lines
//            "k rrrr iiii" (hex Q2.14) and "END"
// ============================================================================
module hadamard_v2_fpga_top #(
    parameter integer CLK_HZ      = 100_000_000,
    parameter integer BAUD        = 115_200,
    parameter integer DEBOUNCE_MS = 10,
    parameter integer PIPE_STAGES = 3,
    parameter integer ROUND_MODE  = 2
)(
    input  wire       clk,
    input  wire       btn_rst,
    input  wire       btn_run,
    input  wire [4:0] sw,
    output wire [3:0] led,
    output wire       uart_txd
);
    localparam integer W = 16, F = 14, NQ = 4, N = 16;
    localparam integer DEB = (CLK_HZ / 1000) * DEBOUNCE_MS;
    localparam signed [W-1:0] ONE = 16'sd16384, QUARTER = 16'sd4096;

    // ---------------------------------------------------- reset + button
    reg [2:0] rs = 3'b111;
    always @(posedge clk) rs <= {rs[1:0], btn_rst};
    wire rst = rs[2];
    wire rst_n = ~rst;

    reg [2:0]  rb = 3'b000;
    reg [31:0] dcnt = 0;
    reg        bstate = 1'b0, bprev = 1'b0;
    always @(posedge clk) begin
        rb <= {rb[1:0], btn_run};
        if (rb[2] != bstate) begin
            if (dcnt >= DEB) begin bstate <= rb[2]; dcnt <= 0; end
            else dcnt <= dcnt + 1;
        end else dcnt <= 0;
        bprev <= bstate;
    end
    wire run_pulse = bstate & ~bprev;

    // ---------------------------------------------------- transform engine
    reg         s_valid;
    reg  [4:0]  s_idx;
    wire        s_ready, m_valid, m_last, busy, done, ovf;
    wire [W-1:0] m_re, m_im;
    wire [NQ-1:0] m_index;
    wire [31:0] cycles, ntr;
    reg  [3:0]  x_q;
    reg         mode_q;

    hadamard_wht #(.WIDTH(W), .FRAC_BITS(F), .MAX_QUBITS(NQ), .PIPE_STAGES(PIPE_STAGES),
        .ROUND_MODE(ROUND_MODE), .SATURATE(1), .MULT_STYLE(0)) u_wht (
        .clk(clk), .rst_n(rst_n),
        .cfg_nq(4'd4), .cfg_mask(4'hF), .cfg_norm(mode_q ? 2'd1 : 2'd0),
        .s_valid(s_valid), .s_ready(s_ready),
        .s_re((s_idx[3:0] == x_q) ? ONE : 16'sd0), .s_im(16'sd0),
        .m_valid(m_valid), .m_ready(1'b1), .m_re(m_re), .m_im(m_im),
        .m_last(m_last), .m_index(m_index),
        .busy(busy), .done(done), .ovf(ovf), .cycles(cycles), .n_transforms(ntr));

    // result capture + checks
    reg [W-1:0] res_re [0:N-1];
    reg [W-1:0] res_im [0:N-1];
    reg         ok_exact, ok_sign, fin, ovf_q, start_tx;
    wire        neg  = ^(x_q & m_index);                    // (-1)^(x.y)
    wire signed [W-1:0] exp_v = neg ? -QUARTER : QUARTER;
    wire signed [W:0]   err   = $signed(m_re) - exp_v;
    wire        near = (err >= -2) && (err <= 2) && (m_im == 0);

    always @(posedge clk) begin
        start_tx <= 1'b0;
        if (rst) begin
            s_valid <= 1'b0; s_idx <= 0; fin <= 1'b0; ok_exact <= 1'b0; ok_sign <= 1'b0;
            ovf_q <= 1'b0; x_q <= 0; mode_q <= 1'b0;
        end else begin
            if (run_pulse && !s_valid && !busy) begin
                x_q <= sw[3:0]; mode_q <= sw[4];
                s_valid <= 1'b1; s_idx <= 0; fin <= 1'b0;
                ok_exact <= 1'b1; ok_sign <= 1'b1;
            end else if (s_valid && s_ready) begin
                if (s_idx == N - 1) s_valid <= 1'b0;
                s_idx <= s_idx + 1;
            end
            if (m_valid) begin
                res_re[m_index] <= m_re;
                res_im[m_index] <= m_im;
                if (!(m_re == exp_v && m_im == 0)) ok_exact <= 1'b0;
                if (!near)                         ok_sign  <= 1'b0;
            end
            if (done) begin fin <= 1'b1; ovf_q <= ovf; start_tx <= 1'b1; end
        end
    end

    assign led = {ovf_q, fin & ok_sign, fin & ok_exact, fin};

    // ---------------------------------------------------- UART report
    function [7:0] hexc;
        input [3:0] v;
        hexc = (v < 10) ? (8'h30 + v) : (8'h37 + v);
    endfunction

    reg  [4:0]  line;          // 0 header, 1..16 amplitudes, 17 END
    reg  [4:0]  col;
    reg         tx_active;
    wire [3:0]  li = line[3:0] - 4'd1;
    wire [15:0] lre = res_re[li], lim = res_im[li];
    wire [15:0] cyc = cycles[15:0];
    reg  [7:0]  ch;
    reg         eol;           // last character of the line
    always @(*) begin
        ch = 8'h20; eol = 1'b0;
        if (line == 0) begin
            case (col)
                0: ch = "H";  1: ch = "A";  2: ch = "D";  3: ch = " ";
                4: ch = "X";  5: ch = "=";  6: ch = hexc(x_q); 7: ch = " ";
                8: ch = "M";  9: ch = "=";  10: ch = mode_q ? "E" : "S"; 11: ch = " ";
                12: ch = "C"; 13: ch = "="; 14: ch = hexc(cyc[15:12]); 15: ch = hexc(cyc[11:8]);
                16: ch = hexc(cyc[7:4]); 17: ch = hexc(cyc[3:0]); 18: ch = 8'h0D;
                default: begin ch = 8'h0A; eol = 1'b1; end
            endcase
        end else if (line <= 16) begin
            case (col)
                0: ch = hexc(li); 1: ch = " ";
                2: ch = hexc(lre[15:12]); 3: ch = hexc(lre[11:8]); 4: ch = hexc(lre[7:4]); 5: ch = hexc(lre[3:0]);
                6: ch = " ";
                7: ch = hexc(lim[15:12]); 8: ch = hexc(lim[11:8]); 9: ch = hexc(lim[7:4]); 10: ch = hexc(lim[3:0]);
                11: ch = 8'h0D;
                default: begin ch = 8'h0A; eol = 1'b1; end
            endcase
        end else begin
            case (col)
                0: ch = "E"; 1: ch = "N"; 2: ch = "D"; 3: ch = 8'h0D;
                default: begin ch = 8'h0A; eol = 1'b1; end
            endcase
        end
    end

    wire tx_busy;
    reg  tx_go;
    reg  wait_busy;
    uart_tx #(.CLKS_PER_BIT(CLK_HZ / BAUD)) u_tx (
        .clk(clk), .rst(rst), .tx_start(tx_go), .tx_data(ch), .tx(uart_txd), .tx_busy(tx_busy));

    always @(posedge clk) begin
        tx_go <= 1'b0;
        if (rst) begin
            tx_active <= 1'b0; line <= 0; col <= 0; wait_busy <= 1'b0;
        end else if (start_tx && !tx_active) begin
            tx_active <= 1'b1; line <= 0; col <= 0; wait_busy <= 1'b0;
        end else if (tx_active) begin
            if (!wait_busy && !tx_busy && !tx_go) begin
                tx_go <= 1'b1; wait_busy <= 1'b1;
            end else if (wait_busy && tx_busy) begin
                wait_busy <= 1'b0;                 // character accepted: advance
                if (eol) begin
                    col <= 0;
                    if (line == 17) tx_active <= 1'b0;
                    else line <= line + 1;
                end else col <= col + 1;
            end
        end
    end
endmodule

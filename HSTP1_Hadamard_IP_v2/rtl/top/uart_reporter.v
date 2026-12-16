`timescale 1ns / 1ps
// ============================================================================
// uart_reporter.v - prints the emulation result as ASCII over the UART
//   QEMU P<p> N<n> C<cycles:8> G<gates:4> S<shots:4> O<ovf>\r\n
//   S<k:2> <re:4> <im:4> <count:4>\r\n          (one line per basis state)
//   END\r\n
// All numbers hexadecimal; re/im are Q2.14 two's complement (WIDTH = 16).
// python/tools/uart_reader.py parses this and compares with Qiskit.
// ============================================================================
module uart_reporter #(
    parameter N_QUBITS = 4,
    parameter WIDTH    = 16,
    parameter CLKS_PER_BIT = 868
)(
    input  wire                           clk,
    input  wire                           rst,
    input  wire                           start,
    output reg                            busy,
    output reg                            done,
    input  wire [2:0]                     prog,
    input  wire [31:0]                    cycles,
    input  wire [15:0]                    gates,
    input  wire [15:0]                    shots,
    input  wire                           ovf,
    input  wire [(1<<N_QUBITS)*WIDTH-1:0] state_re_flat,
    input  wire [(1<<N_QUBITS)*WIDTH-1:0] state_im_flat,
    output wire [N_QUBITS-1:0]            hist_addr,
    input  wire [15:0]                    hist_count,
    output wire                           uart_txd
);
    localparam DIM = 1 << N_QUBITS;
    localparam HDR_LEN = 37, ST_LEN = 22, END_LEN = 5;

    reg  [5:0]  line;      // 0 header, 1..DIM states, DIM+1 end
    reg  [5:0]  col;
    reg         tx_start;
    reg  [7:0]  ch;
    wire        tx_busy;
    reg         wait_busy;

    wire [5:0]          line_m1 = line - 6'd1;
    wire [N_QUBITS-1:0] k = line_m1[N_QUBITS-1:0];
    assign hist_addr = k;
    wire [15:0] re = state_re_flat[k*WIDTH +: 16];
    wire [15:0] im = state_im_flat[k*WIDTH +: 16];

    function [7:0] hx;
        input [3:0] n;
        begin hx = (n < 4'd10) ? (8'd48 + {4'd0, n}) : (8'd55 + {4'd0, n}); end
    endfunction

    wire [5:0] len = (line == 0) ? HDR_LEN : (line <= DIM) ? ST_LEN : END_LEN;

    always @* begin
        ch = " ";
        if (line == 0) begin
            case (col)
                0: ch = "Q"; 1: ch = "E"; 2: ch = "M"; 3: ch = "U"; 5: ch = "P";
                6: ch = hx({1'b0, prog}); 8: ch = "N"; 9: ch = hx(N_QUBITS);
                11: ch = "C";
                12: ch = hx(cycles[31:28]); 13: ch = hx(cycles[27:24]); 14: ch = hx(cycles[23:20]);
                15: ch = hx(cycles[19:16]); 16: ch = hx(cycles[15:12]); 17: ch = hx(cycles[11:8]);
                18: ch = hx(cycles[7:4]);   19: ch = hx(cycles[3:0]);
                21: ch = "G";
                22: ch = hx(gates[15:12]); 23: ch = hx(gates[11:8]); 24: ch = hx(gates[7:4]); 25: ch = hx(gates[3:0]);
                27: ch = "S";
                28: ch = hx(shots[15:12]); 29: ch = hx(shots[11:8]); 30: ch = hx(shots[7:4]); 31: ch = hx(shots[3:0]);
                33: ch = "O"; 34: ch = hx({3'd0, ovf});
                35: ch = 8'h0D; 36: ch = 8'h0A;
                default: ch = " ";
            endcase
        end else if (line <= DIM) begin
            case (col)
                0: ch = "S";
                1: ch = hx(line_m1[5:4] == 2'd0 ? 4'd0 : {2'd0, line_m1[5:4]}); 2: ch = hx(line_m1[3:0]);
                4: ch = hx(re[15:12]); 5: ch = hx(re[11:8]); 6: ch = hx(re[7:4]); 7: ch = hx(re[3:0]);
                9: ch = hx(im[15:12]); 10: ch = hx(im[11:8]); 11: ch = hx(im[7:4]); 12: ch = hx(im[3:0]);
                14: ch = hx(hist_count[15:12]); 15: ch = hx(hist_count[11:8]);
                16: ch = hx(hist_count[7:4]);   17: ch = hx(hist_count[3:0]);
                20: ch = 8'h0D; 21: ch = 8'h0A;
                default: ch = " ";
            endcase
        end else begin
            case (col)
                0: ch = "E"; 1: ch = "N"; 2: ch = "D"; 3: ch = 8'h0D; default: ch = 8'h0A;
            endcase
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            busy <= 0; done <= 0; line <= 0; col <= 0; tx_start <= 0; wait_busy <= 0;
        end else begin
            tx_start <= 1'b0;
            if (!busy) begin
                if (start) begin busy <= 1; done <= 0; line <= 0; col <= 0; end
            end else if (wait_busy) begin
                if (!tx_busy && !tx_start) wait_busy <= 1'b0;   // previous char sent
            end else if (!tx_busy) begin
                tx_start  <= 1'b1;
                wait_busy <= 1'b1;
                if (col == len - 1) begin
                    col <= 0;
                    if (line == DIM + 1) begin busy <= 0; done <= 1; end
                    else line <= line + 1;
                end else col <= col + 1;
            end
        end
    end

    // ch is sampled together with tx_start (registered copy)
    reg [7:0] ch_q;
    always @(posedge clk) if (!busy || !wait_busy) ch_q <= ch;
    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (.clk(clk), .rst(rst), .tx_start(tx_start),
        .tx_data(ch_q), .tx(uart_txd), .tx_busy(tx_busy));
endmodule

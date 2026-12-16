`timescale 1ns / 1ps
// ============================================================================
// qemu_fpga_top.v  -  board-level demonstrator of the enhanced emulator
// ----------------------------------------------------------------------------
//   sw[2:0]   select one of 8 ROM programs (qprog_rom.v):
//             0 Bell  1 GHZ-3  2 full adder (1+1+1)  3 teleportation |psi>
//             4 QFT-3 on |5>  5 Grover-2 (|11>)  6 Deutsch-Jozsa-3
//             7 RY/CRZ/RX rotations (generic-U path)
//   btn_run   run: engine -> SHOTS hardware measurements -> UART report
//   btn_rst   synchronous reset
//   led[0] busy   led[1] done   led[2] overflow / illegal instruction
//   led[3] heartbeat (~1.5 Hz at 100 MHz)
//   uart_txd  115200 8N1 report (python/tools/uart_reader.py)
// Only 11 I/O are needed, independent of the number of qubits (the baseline
// 16/24-bit stages needed 128/192 I/O and could not be placed).
// ============================================================================
module qemu_fpga_top #(
    parameter CLK_HZ       = 100_000_000,
    parameter BAUD         = 115_200,
    parameter N_QUBITS     = 4,
    parameter WIDTH        = 16,
    parameter FRAC_BITS    = 14,
    parameter PIPE_STAGES  = 3,
    parameter ROUND_MODE   = 0,
    parameter SHOTS        = 1000,
    parameter DEBOUNCE_CYC = 1_000_000          // 10 ms at 100 MHz
)(
    input  wire       clk,
    input  wire       btn_rst,
    input  wire       btn_run,
    input  wire [2:0] sw,
    output wire [3:0] led,
    output wire       uart_txd
);
    localparam DIM = 1 << N_QUBITS;

    // --------------------------------------------- reset / button conditioning
    reg [2:0] rst_sync = 3'b111;
    always @(posedge clk) rst_sync <= {rst_sync[1:0], btn_rst};
    wire rst = rst_sync[2];

    reg [2:0]  run_sync = 0;
    reg [23:0] deb_cnt  = 0;
    reg        run_stable = 0, run_prev = 0;
    always @(posedge clk) begin
        run_sync <= {run_sync[1:0], btn_run};
        if (run_sync[2] == run_stable) deb_cnt <= 0;
        else if (deb_cnt == DEBOUNCE_CYC - 1) begin run_stable <= run_sync[2]; deb_cnt <= 0; end
        else deb_cnt <= deb_cnt + 1;
        run_prev <= run_stable;
    end
    wire run_pulse = run_stable & ~run_prev;

    reg [2:0] sw_q;
    always @(posedge clk) sw_q <= sw;

    // ------------------------------------------------------------ datapath
    reg  [2:0]  prog_sel;
    wire [7:0]  iaddr;
    wire [31:0] instr;
    qprog_rom u_rom (.clk(clk), .prog(prog_sel), .addr(iaddr[5:0]), .data(instr));

    reg  eng_start, smp_start, rpt_start;
    wire eng_busy, eng_done, eng_err, eng_ovf;
    wire [31:0] cycles; wire [15:0] gates;
    wire [DIM*WIDTH-1:0] sre, sim;
    qsv_engine #(.N_QUBITS(N_QUBITS), .WIDTH(WIDTH), .FRAC_BITS(FRAC_BITS),
                 .PIPE_STAGES(PIPE_STAGES), .ROUND_MODE(ROUND_MODE)) u_eng (
        .clk(clk), .rst(rst), .start(eng_start), .busy(eng_busy), .done(eng_done), .error(eng_err),
        .instr_addr(iaddr), .instr_data(instr), .rd_addr({N_QUBITS{1'b0}}), .rd_re(), .rd_im(),
        .state_re_flat(sre), .state_im_flat(sim), .ovf_sticky(eng_ovf),
        .cycle_count(cycles), .gate_count(gates), .pc_out());

    wire smp_busy, smp_done;
    wire [N_QUBITS-1:0] haddr; wire [15:0] hcount;
    qsv_sampler #(.N_QUBITS(N_QUBITS), .WIDTH(WIDTH), .FRAC_BITS(FRAC_BITS)) u_smp (
        .clk(clk), .rst(rst), .start(smp_start), .n_shots(SHOTS[15:0]),
        .state_re_flat(sre), .state_im_flat(sim), .busy(smp_busy), .done(smp_done),
        .hist_addr(haddr), .hist_count(hcount), .sample_valid(), .sample());

    wire rpt_busy, rpt_done;
    uart_reporter #(.N_QUBITS(N_QUBITS), .WIDTH(WIDTH), .CLKS_PER_BIT(CLK_HZ / BAUD)) u_rpt (
        .clk(clk), .rst(rst), .start(rpt_start), .busy(rpt_busy), .done(rpt_done),
        .prog(prog_sel), .cycles(cycles), .gates(gates), .shots(SHOTS[15:0]), .ovf(eng_ovf | eng_err),
        .state_re_flat(sre), .state_im_flat(sim), .hist_addr(haddr), .hist_count(hcount),
        .uart_txd(uart_txd));

    // ------------------------------------------------------------ sequencer
    localparam [2:0] Q_IDLE = 0, Q_ENG = 1, Q_SMP = 2, Q_RPT = 3, Q_DONE = 4;
    reg [2:0] q;
    always @(posedge clk) begin
        if (rst) begin
            q <= Q_IDLE; eng_start <= 0; smp_start <= 0; rpt_start <= 0; prog_sel <= 0;
        end else begin
            eng_start <= 0; smp_start <= 0; rpt_start <= 0;
            case (q)
                Q_IDLE, Q_DONE: if (run_pulse) begin
                    prog_sel <= sw_q; eng_start <= 1; q <= Q_ENG;
                end
                Q_ENG: if (eng_done && !eng_start) begin smp_start <= 1; q <= Q_SMP; end
                Q_SMP: if (smp_done && !smp_start) begin rpt_start <= 1; q <= Q_RPT; end
                Q_RPT: if (rpt_done && !rpt_start) q <= Q_DONE;
                default: q <= Q_IDLE;
            endcase
        end
    end

    reg [25:0] hb = 0;
    always @(posedge clk) hb <= hb + 1;
    assign led[0] = (q == Q_ENG) | (q == Q_SMP) | (q == Q_RPT);
    assign led[1] = (q == Q_DONE);
    assign led[2] = eng_ovf | eng_err;
    assign led[3] = hb[25];
endmodule

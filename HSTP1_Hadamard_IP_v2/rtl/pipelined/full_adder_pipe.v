`timescale 1ns / 1ps
// ============================================================================
// full_adder_pipe.v  -  Stage 1 enhanced: pipelined reversible arithmetic
//   quantum_full_adder_pipe : the baseline 4-gate reversible adder split into
//                             2 pipeline stages (G1,G2 | G3,G4), 1 result/clk
//   reversible_adder_nbit   : N-bit ripple adder built from N baseline
//                             quantum_full_adder cells, one cell per pipeline
//                             stage (operand skew + result de-skew), so the
//                             clock period is one full-adder delay for any N
// Re-uses the UNCHANGED baseline modules toffoli_gate, cnot_gate and
// quantum_full_adder from baseline/rtl/full_adder.v.
// ============================================================================
module quantum_full_adder_pipe (
    input  wire clk,
    input  wire rst,
    input  wire in_valid,
    input  wire A, B, Cin,
    output reg  out_valid,
    output reg  Sum, Cout
);
    // ---- stage 1: G1 = Toffoli(A,B,0), G2 = CNOT(A -> B) -------------------
    wire carry1, b2;
    toffoli_gate G1 (.c1(A), .c2(B), .t_in(1'b0), .c1_out(), .c2_out(), .t_out(carry1));
    cnot_gate    G2 (.c(A), .t_in(B), .c_out(), .t_out(b2));
    reg  s1_v, s1_carry, s1_b, s1_cin;
    always @(posedge clk) begin
        if (rst) s1_v <= 1'b0; else s1_v <= in_valid;
        s1_carry <= carry1; s1_b <= b2; s1_cin <= Cin;
    end
    // ---- stage 2: G3 = Toffoli(B',Cin,carry), G4 = CNOT(B' -> Cin) ---------
    wire cout2, sum2;
    toffoli_gate G3 (.c1(s1_b), .c2(s1_cin), .t_in(s1_carry), .c1_out(), .c2_out(), .t_out(cout2));
    cnot_gate    G4 (.c(s1_b), .t_in(s1_cin), .c_out(), .t_out(sum2));
    always @(posedge clk) begin
        if (rst) out_valid <= 1'b0; else out_valid <= s1_v;
        Sum <= sum2; Cout <= cout2;
    end
endmodule

module reversible_adder_nbit #(
    parameter N = 4
)(
    input  wire         clk,
    input  wire         rst,
    input  wire         in_valid,
    input  wire [N-1:0] a,
    input  wire [N-1:0] b,
    input  wire         cin,
    output wire         out_valid,
    output wire [N-1:0] sum,
    output wire         cout
);
    reg [N-1:0] a_d [0:N-1];
    reg [N-1:0] b_d [0:N-1];
    reg [N-1:0] s_d [0:N-1];
    reg         c_d [0:N-1];
    reg         v_d [0:N-1];

    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : g_bit
            wire ai, bi, ci, vi, s_bit, c_bit;
            wire [N-1:0] a_in, b_in, sprev;
            if (i == 0) begin : g_first
                assign ai = a[0];  assign bi = b[0];  assign ci = cin;  assign vi = in_valid;
                assign a_in = a;   assign b_in = b;   assign sprev = {N{1'b0}};
            end else begin : g_next
                assign ai = a_d[i-1][i];  assign bi = b_d[i-1][i];
                assign ci = c_d[i-1];     assign vi = v_d[i-1];
                assign a_in = a_d[i-1];   assign b_in = b_d[i-1];  assign sprev = s_d[i-1];
            end
            quantum_full_adder FA (.A(ai), .B(bi), .Cin(ci), .Sum(s_bit), .Cout(c_bit));
            always @(posedge clk) begin
                if (rst) v_d[i] <= 1'b0; else v_d[i] <= vi;
                a_d[i] <= a_in;
                b_d[i] <= b_in;
                c_d[i] <= c_bit;
                s_d[i] <= sprev | ({{(N-1){1'b0}}, s_bit} << i);
            end
        end
    endgenerate

    assign out_valid = v_d[N-1];
    assign sum       = s_d[N-1];
    assign cout      = c_d[N-1];
endmodule

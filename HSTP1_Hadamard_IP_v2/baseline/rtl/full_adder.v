`timescale 1ns / 1ps
// full_adder.v
module toffoli_gate(
    input c1, c2, t_in,
    output c1_out, c2_out, t_out
);
    assign c1_out = c1;
    assign c2_out = c2;
    assign t_out  = t_in ^ (c1 & c2);
endmodule
module cnot_gate(
    input c, t_in,
    output c_out, t_out
);
    assign c_out = c;
    assign t_out = t_in ^ c;
endmodule
module quantum_full_adder(
    input A, B, Cin,
    output Sum, Cout
);
    wire b_after_gate2;
    wire carry_after_gate1;
    // Gate 1: Toffoli(A, B, 0)
    toffoli_gate G1(
        .c1(A),
        .c2(B),
        .t_in(1'b0),
        .c1_out(),
        .c2_out(),
        .t_out(carry_after_gate1)
    );
    // Gate 2: CNOT(A -> B)
    cnot_gate G2(
        .c(A),
        .t_in(B),
        .c_out(),
        .t_out(b_after_gate2)
    );
    // Gate 3: Toffoli(B_new, Cin, carry)
    toffoli_gate G3(
        .c1(b_after_gate2),
        .c2(Cin),
        .t_in(carry_after_gate1),
        .c1_out(),
        .c2_out(),
        .t_out(Cout)
    );
    // Gate 4: CNOT(B_new -> Cin)
    cnot_gate G4(
        .c(b_after_gate2),
        .t_in(Cin),
        .c_out(),
        .t_out(Sum)
    );
endmodule

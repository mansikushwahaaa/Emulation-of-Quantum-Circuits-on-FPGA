`timescale 1ns / 1ps
// ============================================================================
// qpipe_reg / qpipe_vld : optional pipeline register (EN=0 -> plain wire)
// Data registers have no reset (lets Vivado absorb them into DSP48E1 / SRL);
// the valid register is synchronously reset.
// ============================================================================
module qpipe_reg #(
    parameter W  = 1,
    parameter EN = 1
)(
    input  wire         clk,
    input  wire         ce,
    input  wire [W-1:0] d,
    output wire [W-1:0] q
);
    generate
        if (EN != 0) begin : g_reg
            reg [W-1:0] r = {W{1'b0}};
            always @(posedge clk) if (ce) r <= d;
            assign q = r;
        end else begin : g_wire
            assign q = d;
        end
    endgenerate
endmodule

module qpipe_vld #(
    parameter EN = 1
)(
    input  wire clk,
    input  wire rst,
    input  wire ce,
    input  wire d,
    output wire q
);
    generate
        if (EN != 0) begin : g_reg
            reg r = 1'b0;
            always @(posedge clk) begin
                if (rst)     r <= 1'b0;
                else if (ce) r <= d;
            end
            assign q = r;
        end else begin : g_wire
            assign q = d;
        end
    endgenerate
endmodule

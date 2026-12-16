`timescale 1ns / 1ps
// ============================================================================
// tb_hadamard_legacy.v - backward-compatibility proof
// hadamard_core v2.0 in "legacy" configuration (PIPE_STAGES=0, ROUND_MODE=0,
// SATURATE=0, INV_SQRT2_OVR = v1 constant, op = H) must be BIT-IDENTICAL to
// the submitted, unchanged hadamard_stage_configurable v1.0 for every input.
// 3 formats x (corner grid + 100k random) inputs.
// ============================================================================
module tb_hadamard_legacy;
    integer errors = 0, checks = 0, i, j, seed = 11;

    // ---------------- 24-bit (the submitted configuration)
    reg  signed [23:0] a24 [0:3];
    wire [23:0] r1_24 [0:3];
    wire [23:0] r2_24 [0:3];
    hadamard_stage_configurable #(24, 22, 24'sd2965822) v1_24 (
        .a_re(a24[0]), .a_im(a24[1]), .b_re(a24[2]), .b_im(a24[3]),
        .out_a_re(r1_24[0]), .out_a_im(r1_24[1]), .out_b_re(r1_24[2]), .out_b_im(r1_24[3]));
    hadamard_core #(.WIDTH(24), .FRAC_BITS(22), .PIPE_STAGES(0), .ROUND_MODE(0), .SATURATE(0),
        .INV_SQRT2_OVR(2965822)) v2_24 (
        .clk(1'b0), .rst_n(1'b1), .in_valid(1'b1), .in_ready(), .in_op(3'd0), .in_user(8'd0),
        .in_last(1'b0), .a_re(a24[0]), .a_im(a24[1]), .b_re(a24[2]), .b_im(a24[3]),
        .out_valid(), .out_ready(1'b1), .out_op(), .out_user(), .out_last(),
        .out_a_re(r2_24[0]), .out_a_im(r2_24[1]), .out_b_re(r2_24[2]), .out_b_im(r2_24[3]), .out_ovf());

    // ---------------- 16-bit and 8-bit (v1 parameterised, constants 11585 / 45)
    reg  signed [15:0] a16 [0:3];
    wire [15:0] r1_16 [0:3];
    wire [15:0] r2_16 [0:3];
    hadamard_stage_configurable #(16, 14, 16'sd11585) v1_16 (
        .a_re(a16[0]), .a_im(a16[1]), .b_re(a16[2]), .b_im(a16[3]),
        .out_a_re(r1_16[0]), .out_a_im(r1_16[1]), .out_b_re(r1_16[2]), .out_b_im(r1_16[3]));
    hadamard_core #(.WIDTH(16), .FRAC_BITS(14), .PIPE_STAGES(0), .ROUND_MODE(0), .SATURATE(0),
        .INV_SQRT2_OVR(11585)) v2_16 (
        .clk(1'b0), .rst_n(1'b1), .in_valid(1'b1), .in_ready(), .in_op(3'd0), .in_user(8'd0),
        .in_last(1'b0), .a_re(a16[0]), .a_im(a16[1]), .b_re(a16[2]), .b_im(a16[3]),
        .out_valid(), .out_ready(1'b1), .out_op(), .out_user(), .out_last(),
        .out_a_re(r2_16[0]), .out_a_im(r2_16[1]), .out_b_re(r2_16[2]), .out_b_im(r2_16[3]), .out_ovf());

    reg  signed [7:0] a8 [0:3];
    wire [7:0] r1_8 [0:3];
    wire [7:0] r2_8 [0:3];
    hadamard_stage_configurable #(8, 6, 8'sd45) v1_8 (
        .a_re(a8[0]), .a_im(a8[1]), .b_re(a8[2]), .b_im(a8[3]),
        .out_a_re(r1_8[0]), .out_a_im(r1_8[1]), .out_b_re(r1_8[2]), .out_b_im(r1_8[3]));
    hadamard_core #(.WIDTH(8), .FRAC_BITS(6), .PIPE_STAGES(0), .ROUND_MODE(0), .SATURATE(0),
        .INV_SQRT2_OVR(45)) v2_8 (
        .clk(1'b0), .rst_n(1'b1), .in_valid(1'b1), .in_ready(), .in_op(3'd0), .in_user(8'd0),
        .in_last(1'b0), .a_re(a8[0]), .a_im(a8[1]), .b_re(a8[2]), .b_im(a8[3]),
        .out_valid(), .out_ready(1'b1), .out_op(), .out_user(), .out_last(),
        .out_a_re(r2_8[0]), .out_a_im(r2_8[1]), .out_b_re(r2_8[2]), .out_b_im(r2_8[3]), .out_ovf());

    task compare;
        begin
            #1;
            for (j = 0; j < 4; j = j + 1) begin
                checks = checks + 3;
                if (r1_24[j] !== r2_24[j] || r1_16[j] !== r2_16[j] || r1_8[j] !== r2_8[j]) begin
                    errors = errors + 1;
                    if (errors < 10) $display("MISMATCH ch%0d: v1 %h/%h/%h  v2 %h/%h/%h", j,
                        r1_24[j], r1_16[j], r1_8[j], r2_24[j], r2_16[j], r2_8[j]);
                end
            end
        end
    endtask

    initial begin
        // exhaustive 8-bit corner grid on the real path + random elsewhere
        for (i = 0; i < 65536; i = i + 1) begin
            a8[0] = i[7:0]; a8[2] = i[15:8]; a8[1] = $random(seed); a8[3] = $random(seed);
            a16[0] = {i[7:0], 8'h00}; a16[2] = {i[15:8], 8'hFF}; a16[1] = $random(seed); a16[3] = $random(seed);
            a24[0] = {i[7:0], 16'h0000}; a24[2] = {i[15:8], 16'hFFFF}; a24[1] = $random(seed); a24[3] = $random(seed);
            compare;
        end
        for (i = 0; i < 100000; i = i + 1) begin
            for (j = 0; j < 4; j = j + 1) begin
                a8[j] = $random(seed); a16[j] = $random(seed); a24[j] = $random(seed);
            end
            compare;
        end
        $display("tb_hadamard_legacy: v2.0 (legacy config) vs v1.0: %0d output words compared, %0d mismatches",
                 checks, errors);
        if (errors == 0) $display("RESULT: PASS"); else $display("RESULT: FAIL");
        $finish;
    end
endmodule

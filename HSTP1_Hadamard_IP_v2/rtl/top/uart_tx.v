`timescale 1ns / 1ps
// uart_tx.v - 8N1 UART transmitter (LSB first), CLKS_PER_BIT = f_clk / baud
module uart_tx #(
    parameter CLKS_PER_BIT = 868          // 100 MHz / 115200
)(
    input  wire       clk,
    input  wire       rst,
    input  wire       tx_start,
    input  wire [7:0] tx_data,
    output reg        tx,
    output wire       tx_busy
);
    reg [15:0] cnt;
    reg [3:0]  bitn;
    reg [9:0]  sh;
    reg        active;
    assign tx_busy = active;
    always @(posedge clk) begin
        if (rst) begin
            tx <= 1'b1; active <= 1'b0; cnt <= 0; bitn <= 0; sh <= 10'h3FF;
        end else if (!active) begin
            tx <= 1'b1;
            if (tx_start) begin
                sh <= {1'b1, tx_data, 1'b0};   // stop, data, start
                active <= 1'b1; cnt <= 0; bitn <= 0;
            end
        end else begin
            tx <= sh[0];
            if (cnt == CLKS_PER_BIT - 1) begin
                cnt <= 0;
                sh  <= {1'b1, sh[9:1]};
                if (bitn == 9) active <= 1'b0;
                bitn <= bitn + 1;
            end else cnt <= cnt + 1;
        end
    end
endmodule

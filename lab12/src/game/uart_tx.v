`timescale 1ns / 1ps
module uart_tx #(parameter DIV = 10'd867)(
    input  wire clk,
    input  wire reset,
    input  wire start,
    input  wire [7:0] data,
    output reg  busy,
    output wire txd
);
    reg [9:0] sh;
    reg [3:0] bitpos;
    reg [9:0] div;
    always @(posedge clk) begin
        if (reset) begin
            busy <= 0; sh <= 10'h3FF; bitpos <= 0; div <= 0;
        end else if (start && !busy) begin
            sh <= {1'b1, data, 1'b0};
            bitpos <= 0; div <= 0; busy <= 1;
        end else if (busy) begin
            if (div == DIV) begin
                div <= 0;
                if (bitpos == 4'd9) busy <= 0;
                else begin sh <= {1'b1, sh[9:1]}; bitpos <= bitpos + 1; end
            end else div <= div + 1;
        end
    end
    assign txd = sh[0];
endmodule

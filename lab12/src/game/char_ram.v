`timescale 1ns / 1ps
// 32 rows x 70 columns character memory. CPU writes, video reads.
module char_ram #(
    parameter integer DEPTH  = 2240,
    parameter integer ADDR_W = 12
)(
    input  wire              wclk,
    input  wire              we,
    input  wire [ADDR_W-1:0] waddr,
    input  wire [7:0]        wdata,
    input  wire              rclk,
    input  wire [ADDR_W-1:0] raddr,
    output reg  [7:0]        rdata
);
    (* ram_style = "block" *) reg [7:0] mem [0:DEPTH-1];
    integer i;
    initial begin
        for (i = 0; i < DEPTH; i = i + 1) mem[i] = 8'h20;
    end
    always @(posedge wclk) if (we) mem[waddr] <= wdata;
    always @(posedge rclk) rdata <= mem[raddr];
endmodule

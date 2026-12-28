`timescale 1ns / 1ps
// 40 KiB instruction ROM (10K x 32 bit), initialized from main.hex.
// Read is synchronous with one cycle latency; the CPU prefetches PC+4 and
// captures the previous q, matching the lab10 imem256 contract.
module imem64 #(
    parameter INIT_FILE = "main.hex"
)(
    input  wire        clock,
    input  wire [13:0] address,   // word address = imemaddr[15:2]
    output reg  [31:0] q
);
    (* rom_style = "block" *) reg [31:0] ram [0:10239];
    integer i;
    initial begin
        for (i = 0; i < 10240; i = i + 1) ram[i] = 32'h00000013; // NOP
        $readmemh(INIT_FILE, ram);
    end
    always @(posedge clock) q <= ram[address];
endmodule

`timescale 1ns / 1ps
// 256 ASCII characters, 16 rows x 9 columns, 12-bit rows (bits 8:0 used).
module font_rom #(
    parameter INIT_FILE = "vga_font.txt"
)(
    input  wire        clk,
    input  wire [11:0] addr,
    output reg  [11:0] data
);
    (* rom_style = "block" *) reg [11:0] rom [0:4095];
    initial $readmemh(INIT_FILE, rom);
    always @(posedge clk) data <= rom[addr];
endmodule

`timescale 1ns / 1ps
//=====================================================================
//  font_rom : 256 个 ASCII 字符的 16x9 点阵字库
//
//  存储组织：
//    地址 = ascii * 16 + line，line = 0~15（字符内的第几行）
//    每个地址存 12bit，其中低 9 位有效，最高 3 位固定为 0；
//    9 个点中"最左边一个点"在 bit0，最右边一个点在 bit8。
//
//  例如 'A' = 0x41，它的第 4 行（line = 3）地址为
//    0x41*16 + 3 = 1043，内容为 0x038 = 0000_0011_1000，
//  即左起第 4~6 个点为 1，与讲义图 11-2 一致。
//
//  $readmemh 读取讲义提供的 vga_font.txt（共 4096 行，每行 3 位十六
//  进制数）。Vivado 综合时把初值写入 BRAM 的 INIT 属性，xsim 仿真时
//  以仿真工作目录为基准读取该文件。
//=====================================================================
module font_rom #(
    parameter         INIT_FILE = "src/vga_font.txt"
)(
    input  wire         clk,
    input  wire [11:0]  addr,       // {ascii[7:0], line[3:0]}
    output reg  [11:0]  data
);

    // rom_style 提示综合器用 Block RAM 实现
    (* rom_style = "block" *) reg [11:0] rom [0:4095];

    initial begin
        $readmemh(INIT_FILE, rom);
    end

    // 同步读 ROM：地址打一拍，数据在下一个时钟沿之后有效
    always @(posedge clk) begin
        data <= rom[addr];
    end

endmodule

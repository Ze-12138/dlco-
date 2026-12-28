`timescale 1ns / 1ps
//=====================================================================
//  imem256 : 256 KiB 指令存储器（64K × 32bit）
//
//  * 用纯 Verilog 推断 Block RAM，不用 IP 核
//  * 上升沿同步读，地址是字地址（由 CPU 的 imemaddr[17:2] 给出）
//  * 上电时用 $readmemh 从 INIT_FILE 装入程序
//
//  为什么是 256 KiB：
//    讲义 9.2.2.2 要求指令存储器总容量 256KB（64K 条指令）。
//    64K × 32bit = 2 Mbit，正好能放进 7A100T 的 BRAM。
//
//  为什么地址只取低 18 位：
//    官方测试集的代码段从 0x8000_0000 开始。我们只取 imemaddr[17:2]
//    作为字地址，0x8000_0000 的低 18 位是 0，于是代码正好落在 0 地址；
//    数据段 0x8000_1000 的低 17 位是 0x1000，也正好对上 dmem 的
//    @00000400（第 1024 个字）初始化位置。
//
//  INIT_FILE 按实验目录设定相对路径，Vivado 独立运行时
//  请将初始化文件加入工程或将参数改为当地路径。
//=====================================================================
module imem256 #(
    parameter INIT_FILE = "sw/demo.hex"
)(
    input  wire        clock,       // 指令存储器时钟（CPU 的上升沿）
    input  wire        we,          // 写使能（本实验恒为 0）
    input  wire [15:0] waddr,       // 写地址（字地址）
    input  wire [31:0] wdata,       // 写数据
    input  wire [15:0] address,     // 读地址（字地址 = imemaddr[17:2]）
    output reg  [31:0] q            // 读出的指令
);

    // 64K × 32bit。ram_style 提示综合器用 Block RAM。
    (* ram_style = "block" *) reg [31:0] ram [0:65535];

    // 上电初始化。综合时 Vivado 会把这段内容写进 BRAM 的 INIT 属性。
    initial begin
        $readmemh(INIT_FILE, ram);
    end

    // 同步读写：上升沿采样地址，数据下一个周期出现在 q 上
    //
    // 为什么明明只读还要留一个写端口：
    //   Vivado 会把"没有写端口 + 初始化文件只有少量非零字"的存储器识别成
    //   小 ROM，并把高地址裁剪掉（实测只剩 1 个 RAMB18）。留一个永远不写的
    //   写端口，综合器就必须按 64K×32 推断完整的 Block RAM（60 个 RAMB36）。
    //   上板使用时 we 接 1'b0，不会真的改写指令。
    always @(posedge clock) begin
        if (we) ram[waddr] <= wdata;
        q <= ram[address];
    end

endmodule

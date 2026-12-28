`timescale 1ns / 1ps
//=====================================================================
//  regfile32 : RV32I 通用寄存器堆（讲义 8.1）
//
//  32 个 32 位寄存器 x0~x31：
//    * 两个读端口：Ra -> busA，Rb -> busB，**组合读**（地址一变数据立刻出来）
//    * 一个写端口：Rw / busW / RegWr，时钟上升沿写入
//    * x0 恒为 0
//
//  ------------------------------------------------------------------
//  x0 怎么保证一直是 0
//  ------------------------------------------------------------------
//  两头都堵上：
//    1. 写：rw == 0 时直接不写，x0 永远改不掉
//    2. 读：ra/rb == 0 时直接输出 0，不依赖存储体里是什么
//  只做第 1 条也能对，但加上第 2 条更保险——万一初始化前读到 x0，
//  也不会冒出 X。
//=====================================================================
module regfile32 (
    input  wire        clk,         // WrClk，写时钟
    input  wire        regwr,       // 写使能，高有效
    input  wire [4:0]  ra,          // 读地址 A（rs1）
    input  wire [4:0]  rb,          // 读地址 B（rs2）
    input  wire [4:0]  rw,          // 写地址（rd）
    input  wire [31:0] busw,        // 写数据
    output wire [31:0] busa,        // 读数据 A
    output wire [31:0] busb         // 读数据 B
);

    reg [31:0] regs [0:31];

    // 上电清零，仿真时不会读到 X
    integer i;
    initial begin
        for (i = 0; i < 32; i = i + 1)
            regs[i] = 32'd0;
    end

    // ---- 写：时钟上升沿，x0 不写 ----
    always @(posedge clk) begin
        if (regwr && (rw != 5'd0))
            regs[rw] <= busw;
    end

    // ---- 读：组合，x0 直接给 0 ----
    assign busa = (ra == 5'd0) ? 32'd0 : regs[ra];
    assign busb = (rb == 5'd0) ? 32'd0 : regs[rb];

endmodule

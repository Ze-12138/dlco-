`timescale 1ns / 1ps
//=====================================================================
//  tick_gen : 时基使能脉冲发生器
//  100MHz 系统时钟 -> 1Hz / 100Hz 单周期使能脉冲 + 2Hz 方波电平
//
//  这里刻意不使用"分频得到的时钟"，而是用时钟使能(clk enable)：
//  - 整个设计只有 100MHz 一个时钟域，不需要做跨时钟域处理
//  - 综合后不会产生额外的时钟树、也不用为分频时钟写时序约束
//  代价是计数器本身还是要跑 100MHz，但对于 Artix-7 完全不是问题。
//
//  CLK_FREQ 是参数，testbench 把它改小就能把"1 秒"压缩成几千个时钟周期。
//  要求 CLK_FREQ 能被 100 整除（100_000_000 / 100 = 1_000_000）。
//=====================================================================
module tick_gen #(
    parameter integer CLK_FREQ = 100_000_000    // 系统时钟频率(Hz)
)(
    input      clk,
    input      rst,             // 同步复位，高有效
    output reg tick_1hz,        // 每 1s 输出 1 个时钟周期宽的高脉冲
    output reg tick_100hz,      // 每 10ms 输出 1 个（秒表百分秒用）
    output reg blink_2hz        // 2Hz 方波电平（闹钟 / 调整位闪烁用）
);
    localparam integer N_1HZ   = CLK_FREQ;        // 1s   的时钟周期数
    localparam integer N_100HZ = CLK_FREQ / 100;  // 10ms 的时钟周期数
    localparam integer N_BLINK = CLK_FREQ / 4;    // 250ms 翻转一次 -> 2Hz

    reg [31:0] c1, c100, cb;

    always @(posedge clk) begin
        if (rst) begin
            c1       <= 32'd0;
            c100     <= 32'd0;
            cb       <= 32'd0;
            tick_1hz <= 1'b0;
            tick_100hz <= 1'b0;
            blink_2hz  <= 1'b0;
        end
        else begin
            // ---- 1Hz 使能 ----
            if (c1 == N_1HZ - 1) begin
                c1       <= 32'd0;
                tick_1hz <= 1'b1;
            end
            else begin
                c1       <= c1 + 1'b1;
                tick_1hz <= 1'b0;
            end

            // ---- 100Hz 使能（秒表每 10ms 走一个百分秒）----
            if (c100 == N_100HZ - 1) begin
                c100       <= 32'd0;
                tick_100hz <= 1'b1;
            end
            else begin
                c100       <= c100 + 1'b1;
                tick_100hz <= 1'b0;
            end

            // ---- 2Hz 方波：每 N_BLINK 个周期翻转一次 ----
            if (cb == N_BLINK - 1) begin
                cb        <= 32'd0;
                blink_2hz <= ~blink_2hz;
            end
            else begin
                cb <= cb + 1'b1;
            end
        end
    end
endmodule

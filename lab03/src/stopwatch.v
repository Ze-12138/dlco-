`timescale 1ns / 1ps
//=====================================================================
//  stopwatch : 秒表（百分之一秒精度）
//
//  用 tick_100hz 做使能，每 10ms 走一个"百分秒"，所以精度就是 1/100 秒。
//  （注意不是用 100Hz 的分频时钟去当时钟，仍然只有 100MHz 一个时钟域）
//
//  run = 1 : 计时        sw[7] 拨上去就跑
//  run = 0 : 暂停并保持   sw[7] 拨下来 -> 停住，显示保持当前值
//  clr = 1 : 清零         sw[8] 拨上去 -> 归零，优先级高于 run
//
//  "停止再重启"就是把 sw[7] 拨下来再拨上去，会从暂停时的值继续往下走。
//
//  量程：分 00~99、秒 00~59、百分秒 00~99，满 100 分钟自动回绕到 0。
//=====================================================================
module stopwatch (
    input             clk,
    input             rst,          // 同步复位，高有效
    input             tick_100hz,   // 10ms 使能
    input             run,          // 1 = 计时, 0 = 暂停
    input             clr,          // 1 = 清零
    output reg [6:0]  min,          // 00 ~ 99
    output reg [5:0]  sec,          // 00 ~ 59
    output reg [6:0]  cs            // 00 ~ 99  百分秒
);
    // 清零时同时停止计数（clr 优先级最高）
    wire tick = tick_100hz & run & ~clr;

    always @(posedge clk) begin
        if (rst | clr) begin
            min <= 7'd0;
            sec <= 6'd0;
            cs  <= 7'd0;
        end
        else if (tick) begin
            if (cs == 7'd99) begin
                cs <= 7'd0;
                if (sec == 6'd59) begin
                    sec <= 6'd0;
                    min <= (min == 7'd99) ? 7'd0 : min + 1'b1;
                end
                else begin
                    sec <= sec + 1'b1;
                end
            end
            else begin
                cs <= cs + 1'b1;
            end
        end
    end
endmodule

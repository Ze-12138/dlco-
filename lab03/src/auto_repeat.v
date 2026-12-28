`timescale 1ns / 1ps
//=====================================================================
//  auto_repeat : 拨码开关"长按连发"
//
//  拨码开关不像按键可以反复按，如果不做连发，把时间从 00:00:00 调到
//  12:30:45 要拨上百次，没法用。所以：
//
//    开关刚拨上去        -> 立刻输出 1 个 pulse（快速拨一下 = 精确 +1）
//    一直保持 DELAY_CYC  -> 开始按 RATE_CYC 周期连续输出（快速调时间）
//    拨回 0              -> 立即停止并清零计时
//
//  "先单发、延迟后才连发"是关键：只要拨动时间短于 DELAY_CYC，就 точно
//  只加 1，不会因为拨动快慢而多跳数。
//
//  DELAY_CYC / RATE_CYC 是参数，testbench 改小即可加速仿真。
//=====================================================================
module auto_repeat #(
    parameter integer DELAY_CYC = 50_000_000,   // 0.5s @100MHz 之后开始连发
    parameter integer RATE_CYC  = 10_000_000    // 连发间隔 0.1s -> 10 次/秒
)(
    input      clk,
    input      rst,
    input      en,          // 消抖后的开关电平
    output reg pulse        // 单周期脉冲
);
    reg        en_d;        // 上一拍的 en，用来找上升沿
    reg        repeat_en;   // 0 = 还在等待期, 1 = 已进入连发期
    reg [31:0] cnt;

    always @(posedge clk) begin
        if (rst) begin
            en_d      <= 1'b0;
            repeat_en <= 1'b0;
            cnt       <= 32'd0;
            pulse     <= 1'b0;
        end
        else begin
            en_d  <= en;
            pulse <= 1'b0;              // 默认无脉冲

            if (en & ~en_d) begin
                // 上升沿：立即发一个脉冲，并重新开始计时
                pulse     <= 1'b1;
                cnt       <= 32'd0;
                repeat_en <= 1'b0;
            end
            else if (!en) begin
                // 开关拨回 0：彻底复位，下次拨上来重新从单发开始
                cnt       <= 32'd0;
                repeat_en <= 1'b0;
            end
            else if (!repeat_en) begin
                // 等待期：数满 DELAY_CYC 后进入连发，并补发一个脉冲
                if (cnt == DELAY_CYC - 1) begin
                    cnt       <= 32'd0;
                    repeat_en <= 1'b1;
                    pulse     <= 1'b1;
                end
                else begin
                    cnt <= cnt + 1'b1;
                end
            end
            else begin
                // 连发期：每 RATE_CYC 个周期发一个脉冲
                if (cnt == RATE_CYC - 1) begin
                    cnt   <= 32'd0;
                    pulse <= 1'b1;
                end
                else begin
                    cnt <= cnt + 1'b1;
                end
            end
        end
    end
endmodule

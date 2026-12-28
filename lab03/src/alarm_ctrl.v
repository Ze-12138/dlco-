`timescale 1ns / 1ps
//=====================================================================
//  alarm_ctrl : 闹钟比较 + 响铃锁存
//
//  当前时间 == 闹钟时间 并且 en = 1 时开始响铃（顶层用 2Hz 让 LED 闪烁）。
//
//  为什么需要锁存：时分秒全相等这个条件只持续 1 秒，如果直接拿它点 LED，
//  就只闪一下就没了，看不见。所以用 ringing 锁存住，连续响 RING_SEC 秒后
//  自动停止；期间把 en 拨回 0 会立即停止并解除锁存。
//
//  复位后闹钟时间默认是 07:00:00（见顶层 HOUR_INIT），所以刚复位时
//  不会和 00:00:00 撞上而误响。
//=====================================================================
module alarm_ctrl #(
    parameter integer RING_SEC = 10     // 响铃持续秒数
)(
    input             clk,
    input             rst,          // 同步复位，高有效
    input             en,           // 闹钟总开关
    input             tick_1hz,     // 1Hz 使能（用来数响了多少秒）
    input      [4:0]  hour,         // 当前时间
    input      [5:0]  min,
    input      [5:0]  sec,
    input      [4:0]  a_hour,       // 闹钟时间
    input      [5:0]  a_min,
    input      [5:0]  a_sec,
    output reg        ringing       // 1 = 响铃中
);
    wire match = (hour == a_hour) && (min == a_min) && (sec == a_sec);

    reg [7:0] cnt;      // 已经响了几秒

    always @(posedge clk) begin
        if (rst | ~en) begin
            // 复位或者把闹钟开关拨回 0：立即停，并解除锁存
            ringing <= 1'b0;
            cnt     <= 8'd0;
        end
        else if (match) begin
            // 命中：立刻响（不用等 1Hz 使能），并把计时清零
            ringing <= 1'b1;
            cnt     <= 8'd0;
        end
        else if (ringing && tick_1hz) begin
            // 命中那一秒过去之后，每来一个 1Hz 使能就数一秒
            if (cnt == RING_SEC - 1) begin
                ringing <= 1'b0;        // 响够 RING_SEC 秒，自动停
                cnt     <= 8'd0;
            end
            else begin
                cnt <= cnt + 1'b1;
            end
        end
    end
endmodule

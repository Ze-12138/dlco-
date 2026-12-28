`timescale 1ns / 1ps
//=====================================================================
//  btn_debounce : 按钮消抖，输出一个干净的"手动时钟"
//
//  实验要求"以按钮为时钟信号"。按钮是机械触点，按下去的那一瞬间电平
//  会抖很多次（几毫秒内几十个毛刺）。如果直接拿来当时钟，按一次会走
//  好几个时钟周期，LFSR 就不是"按一下移一位"了。
//
//  这里的做法：连续保持 MS 毫秒不变才认可新电平，认可后由一个触发器
//  输出。触发器输出没有毛刺，所以这一根线就是一个干净的方波：
//      按下并保持 -> 上升沿（存储器走 1 个时钟周期）
//      松开并保持 -> 下降沿
//      按住不动   -> 电平不变，不再有时钟沿
//
//  也就是说：按一下 = 一个时钟周期，想走几个周期就按几下。
//
//  这个慢速时钟在顶层会经过一个 BUFG 再送给 LFSR，让 Vivado 知道它
//  是一条时钟线，而不是普通组合信号。
//=====================================================================
module btn_debounce #(
    parameter integer CLK_FREQ = 100_000_000,   // 输入时钟频率(Hz)
    parameter integer MS       = 10             // 需要稳定多少毫秒才认可
)(
    input  wire clk,        // 100MHz
    input  wire rst,        // 同步复位，高有效
    input  wire btn,        // 原始按钮，按下为高
    output reg  out         // 消抖后的电平（当手动时钟用）
);

    // 需要稳定多少个时钟周期：CLK_FREQ / 1000 * MS
    localparam integer N = (CLK_FREQ / 1000) * MS;

    reg [1:0]  sync;        // 两级同步，防亚稳态
    reg [31:0] cnt;         // 稳定计数器
    reg        level;       // 已认可的电平

    always @(posedge clk) begin
        if (rst) begin
            sync  <= 2'b00;
            cnt   <= 32'd0;
            level <= 1'b0;
        end
        else begin
            sync <= {sync[0], btn};      // 打两拍进 100MHz 时钟域

            if (sync[1] == level) begin
                // 和已认可的电平一致：抖动或没在按，计数器清零
                cnt <= 32'd0;
            end
            else if (cnt == N - 1) begin
                // 连续 N 个周期都是新电平，认可它
                level <= sync[1];
                cnt   <= 32'd0;
            end
            else begin
                cnt <= cnt + 1'b1;
            end
        end
    end

    // 再打一拍输出：out 是纯触发器的输出，无毛刺，可以直接当时钟用
    always @(posedge clk) begin
        if (rst) out <= 1'b0;
        else     out <= level;
    end

endmodule

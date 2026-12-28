`timescale 1ns / 1ps
//=====================================================================
//  disp_mux : 8 位数码管动态扫描 + 译码
//
//  Nexys A7 的数码管是共阳极，位选 An 和段选 F 都是**低有效**。
//  段序和约束文件一致：F[0]=ca, F[1]=cb, ... F[6]=cg, F[7]=dp
//  所以内部统一用 {dp, g, f, e, d, c, b, a} 的顺序，0 表示亮。
//
//  disp[31:0] : 8 个显示码，每 4 位一个（半个字节）
//               disp[3:0]   -> 最右边那位
//               disp[31:28] -> 最左边那位
//               取值 0~9 = 数字, A = '-', B = 'A', C = 'C', d = 'd',
//               E = 'E', 其它(默认) = 熄灭
//               用"显示码"而不是直接传七段码，是为了让译码只写一份，
//               顶层只管拼"要显示什么"，不用关心段怎么接。
//  dig_en[7:0]: 1 = 该位点亮。顶层用它做闪烁（调时时让被调的那两位一闪一闪）
//  dp[7:0]    : 1 = 该位的小数点也点亮
//
//  扫描原理：8 位数码管共用同一组段选线，只有位选不同，所以任意时刻只点亮
//  一位，靠人眼视觉暂留看成 8 位同时亮。每位点亮 1ms，一轮 8ms，
//  刷新率 125Hz，远高于人眼闪烁感知，也不会和 2Hz 的闪烁打架。
//
//  位选和段选在同一个 always 块里用同一个 sel 寄存输出，所以换位瞬间
//  两者是同时更新的，不会出现"上一位的段码显示在下一位"的串码现象。
//=====================================================================
module disp_mux #(
    parameter integer SCAN_DIV = 100_000    // 每位点亮时间(100MHz 周期数) = 1ms
)(
    input             clk,
    input             rst,          // 同步复位，高有效
    input      [31:0] disp,
    input      [7:0]  dig_en,
    input      [7:0]  dp,
    output reg [7:0]  An,           // 位选，低有效
    output reg [7:0]  F             // 段选 {dp,g,f,e,d,c,b,a}，低有效
);
    // ---- 显示码 -> 七段码（低有效，位序 gfedcba）----
    function [6:0] dec7;
        input [3:0] b;
        begin
            case (b)
                4'h0: dec7 = 7'b1000000;    // 0
                4'h1: dec7 = 7'b1111001;    // 1
                4'h2: dec7 = 7'b0100100;    // 2
                4'h3: dec7 = 7'b0110000;    // 3
                4'h4: dec7 = 7'b0011001;    // 4
                4'h5: dec7 = 7'b0010010;    // 5
                4'h6: dec7 = 7'b0000010;    // 6
                4'h7: dec7 = 7'b1111000;    // 7
                4'h8: dec7 = 7'b0000000;    // 8
                4'h9: dec7 = 7'b0010000;    // 9（注意 d 段要亮，别写成 0011000）
                4'hA: dec7 = 7'b0111111;    // '-'  只有 g 段亮
                4'hB: dec7 = 7'b0001000;    // 'A'
                4'hC: dec7 = 7'b1000110;    // 'C'
                4'hD: dec7 = 7'b0100001;    // 'd'
                4'hE: dec7 = 7'b0000110;    // 'E'
                default: dec7 = 7'b1111111; // 熄灭
            endcase
        end
    endfunction

    reg [31:0] cnt;
    reg [2:0]  sel;         // 当前扫描到哪一位
    reg [3:0]  cur;         // 当前位的显示码

    // ---- 扫描计数器：每 SCAN_DIV 个时钟换下一位 ----
    always @(posedge clk) begin
        if (rst) begin
            cnt <= 32'd0;
            sel <= 3'd0;
        end
        else if (cnt == SCAN_DIV - 1) begin
            cnt <= 32'd0;
            sel <= sel + 1'b1;
        end
        else begin
            cnt <= cnt + 1'b1;
        end
    end

    // ---- 取出当前位要显示的码 ----
    always @(*) begin
        case (sel)
            3'd0:    cur = disp[3:0];
            3'd1:    cur = disp[7:4];
            3'd2:    cur = disp[11:8];
            3'd3:    cur = disp[15:12];
            3'd4:    cur = disp[19:16];
            3'd5:    cur = disp[23:20];
            3'd6:    cur = disp[27:24];
            3'd7:    cur = disp[31:28];
            default: cur = 4'hF;
        endcase
    end

    // ---- 位选 + 段选同时寄存输出 ----
    always @(posedge clk) begin
        An <= ~(8'b0000_0001 << sel);       // An[0] 对应最右边那一位
        F  <= dig_en[sel] ? {~dp[sel], dec7(cur)} : 8'b1111_1111;
    end
endmodule

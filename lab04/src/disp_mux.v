`timescale 1ns / 1ps
//=====================================================================
//  disp_mux : 8 位数码管动态扫描 + 译码
//
//  Nexys A7 上的数码管是共阳极，位选 An 和段选 F 都是**低有效**。
//  端口和约束文件一致：F[0]=ca, F[1]=cb, ... F[6]=cg, F[7]=dp
//  模块内部统一按 {dp, g, f, e, d, c, b, a} 的顺序，0 表示点亮。
//
//  disp[31:0] : 8 个显示码，每 4 位一个（十六进制半字节）
//               disp[3:0]   -> 最右边那位
//               disp[31:28] -> 最左边那位
//               取值 0~9 = 数字, A/b/C/d/E/F = 字母，按标准十六进制译码
//
//               b 和 d 用小写：七段管上的大写 B 和 8、大写 D 和 0 长得
//               一模一样，小写 b / d 才能一眼分开（数码管显示的惯用做法）。
//
//  blank[7:0] : 1 = 强制这一位熄灭
//
//               0~F 十六个显示码现在**全都有意义**了，"这位不显示"没法再
//               靠某个码来兼作，必须单独给一根信号。
//               （早先的版本拿 4'hF 当"熄灭"码，结果和块 RAM 的初值
//               f0~ff 撞车——高 4 位永远是 F，An[3] 那位上电后一直不亮。
//               这个 bug 已经去掉，改成这里用 blank 明说。）
//
//  dp[7:0]    : 1 = 该位的小数点也点亮
//
//  扫描原理：8 位数码管共用同一组段选线，只有位选不同。任意时刻只点亮
//  一位，靠视觉暂留看起来 8 位同时亮。每位亮 1ms，一圈 8ms，刷新率
//  125Hz，远高于人眼闪烁感知，所以即使有 2Hz 的闪烁也不受影响。
//
//  位选和段选在同一个 always 块里用同一个 sel 寄存输出，换位瞬间
//  两者同时更新，不会出现"上一位的段码显示在下一位"的串码现象。
//=====================================================================
module disp_mux #(
    parameter integer SCAN_DIV = 100_000    // 每位保持的时钟数(100MHz 下 = 1ms)
)(
    input             clk,
    input             rst,          // 同步复位，高有效
    input      [31:0] disp,
    input      [7:0]  blank,        // 1 = 该位熄灭
    input      [7:0]  dp,
    output reg [7:0]  An,           // 位选，低有效
    output reg [7:0]  F             // 段选 {dp,g,f,e,d,c,b,a}，低有效
);
    // ---- 显示码 -> 段码（低有效，位序 gfedcba）----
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
                4'h9: dec7 = 7'b0010000;    // 9
                4'hA: dec7 = 7'b0001000;    // A
                4'hB: dec7 = 7'b0000011;    // b（小写，避免和大写 B 混）
                4'hC: dec7 = 7'b1000110;    // C
                4'hD: dec7 = 7'b0100001;    // d（小写）
                4'hE: dec7 = 7'b0000110;    // E
                4'hF: dec7 = 7'b0001110;    // F
                default: dec7 = 7'b1111111; // 熄灭
            endcase
        end
    endfunction

    reg [31:0] cnt;
    reg [2:0]  sel;         // 当前扫描到哪一位
    reg [3:0]  cur;         // 当前位要显示的数

    // ---- 扫描计数器：每 SCAN_DIV 个时钟换一位 ----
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

    // ---- 取出当前位要显示的数 ----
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
        if (rst) begin
            An <= 8'hFF;                    // 全灭
            F  <= 8'hFF;
        end
        else begin
            An <= ~(8'b0000_0001 << sel);   // An[0] 对应最右边一位
            // 该位被 blank 拉掉就整段熄灭（段选全 1），否则正常译码 + 小数点
            F  <= blank[sel] ? 8'hFF : {~dp[sel], dec7(cur)};
        end
    end
endmodule

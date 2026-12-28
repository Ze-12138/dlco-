`timescale 1ns / 1ps
//=====================================================================
//  Lab3 : NexysA7-100T 60 秒十进制计时器
//  100MHz -> 1Hz 分频，用分频得到的 1Hz 时钟计数，两位数码管显示 00~59
//  控制 : sw0 = 清零(rst, 高有效)    sw1 = 开始/暂停(1=计数, 0=暂停)
//  提示 : 59 -> 00 时 led[2] 亮一个 1Hz 周期(1 秒)
//=====================================================================

//======================== 100MHz -> 1Hz 分频器 ========================
// 每 CLK_FREQ/2 个输入周期翻转一次，输出占空比 50% 的 1Hz 方波。
// CLK_FREQ 做成参数：testbench 里改成 4，就能把"1 秒"压缩成 4 个时钟。
module clk_1hz #(
    parameter integer CLK_FREQ = 100_000_000    // 输入时钟频率(Hz)
)(
    input      clk_100m,    // 100MHz 系统时钟
    input      rst,         // 高电平清零
    output reg clk_1hz      // 1Hz 方波输出
);
    localparam integer HALF = CLK_FREQ / 2;     // 半周期需要计的输入周期数
    reg [31:0] cnt;

    always @(posedge clk_100m) begin
        if (rst) begin
            cnt     <= 32'd0;
            clk_1hz <= 1'b0;
        end
        else if (cnt == HALF - 1) begin
            cnt     <= 32'd0;
            clk_1hz <= ~clk_1hz;    // 翻转 -> 周期 = CLK_FREQ 个输入周期 = 1 秒
        end
        else begin
            cnt <= cnt + 1'b1;
        end
    end
endmodule

//======================== 通用 BCD 计数器 ============================
// rst 优先级最高(高于 en)，所以暂停状态下也能清零。
// rco 在 Q 从 LIMIT-1 回卷到 0 的那一拍拉高，并保持一个 clk 周期。
// rst 必须做成异步复位：本模块的 clk 就是 clk_1hz，而分频器在 rst 期间会把
// clk_1hz 钳在 0，期间根本没有时钟沿。若这里写成同步复位，清零永远执行不到
// (仿真里 Q 会一直是 x，上板则表现为 sw0 清零失效)。
module counter #(
    parameter integer LIMIT = 10     // 计数上限(个位 10 / 十位 6)
)(
    input            clk,
    input            rst,      // 高电平清零(异步)
    input            en,       // 1 = 计数, 0 = 保持
    output reg [3:0] Q,        // 当前计数值
    output reg       rco       // 回卷标志(进位输出)
);
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            Q   <= 4'd0;
            rco <= 1'b0;
        end
        else if (en) begin
            if (Q == LIMIT - 1) begin
                Q   <= 4'd0;
                rco <= 1'b1;     // 本拍回卷，产生进位
            end
            else begin
                Q   <= Q + 1'b1;
                rco <= 1'b0;
            end
        end
        else begin
            rco <= 1'b0;         // 暂停时不产生进位
        end
    end
endmodule

//=================== 两位数码管动态扫描 + 七段译码 ===================
// 位选和段码都在同一个 always 块里更新、并且打一拍寄存：
// 既不会出现"一个 reg 被两个 always 块驱动"的多驱动错误，
// 也消除了位切换瞬间的译码毛刺。
module scan_2dig #(
    parameter integer SCAN_DIV = 50_000   // 每位点亮时间(100MHz 周期数) = 500us, 刷新率 1kHz
)(
    input            clk_100m,
    input            rst,        // 高电平清零
    input      [3:0] dis0,       // 个位 BCD
    input      [3:0] dis1,       // 十位 BCD
    output reg [7:0] seg_an,     // 位选，低有效
    output reg [6:0] seg_hex     // 段码，低有效，顺序 gfedcba
);
    // BCD -> 七段码(低有效)
    function [6:0] dec7;
        input [3:0] b;
        begin
            case (b)
                4'd0: dec7 = 7'b1000000;
                4'd1: dec7 = 7'b1111001;
                4'd2: dec7 = 7'b0100100;
                4'd3: dec7 = 7'b0110000;
                4'd4: dec7 = 7'b0011001;
                4'd5: dec7 = 7'b0010010;
                4'd6: dec7 = 7'b0000010;
                4'd7: dec7 = 7'b1111000;
                4'd8: dec7 = 7'b0000000;
                4'd9: dec7 = 7'b0010000;     // 注意 d 段要点亮，不能写成 0011000
                default: dec7 = 7'b1111111;  // 非 BCD 值一律熄灭
            endcase
        end
    endfunction

    reg [15:0] cnt_scan;
    reg        sel = 1'b0;              // 0 = 个位, 1 = 十位

    // 扫描分频：每 SCAN_DIV 个 100MHz 周期换一位
    always @(posedge clk_100m) begin
        if (rst) begin
            cnt_scan <= 16'd0;
            sel      <= 1'b0;
        end
        else if (cnt_scan == SCAN_DIV - 1) begin
            cnt_scan <= 16'd0;
            sel      <= ~sel;
        end
        else begin
            cnt_scan <= cnt_scan + 1'b1;
        end
    end

    // 位选和段码都由"当前的 sel"译出，各自打一拍寄存：
    // 同源所以两者永远配套，寄存输出又消除了换位瞬间的译码毛刺。
    // 关键是每拍都跟随 sel/dis 更新，而不是只在换位那一刻锁存 ——
    // 否则复位释放后的整个扫描周期里，位选已经是个位、段码却还停在复位值上。
    always @(posedge clk_100m) begin
        seg_an  <= sel ? 8'b1111_1101 : 8'b1111_1110;
        seg_hex <= sel ? dec7(dis1)   : dec7(dis0);
    end
endmodule

//======================== 顶层：60 秒计时器 ==========================
module timer_top #(
    parameter integer CLK_FREQ = 100_000_000
)(
    input            clk_100m,      // 100MHz 板载时钟
    input            rst,           // sw0, 高电平清零
    input            start_pause,   // sw1, 1 = 开始计数, 0 = 暂停
    output     [7:0] AN,            // 数码管位选
    output     [6:0] seg,           // 数码管段码
    output           led_tip        // 59 -> 00 时亮一个 1Hz 周期
);
    wire       clk_1hz;     // 分频得到的 1Hz 计数时钟
    wire [3:0] ones;        // 个位
    wire [3:0] tens;        // 十位
    wire       carry;       // 个位 -> 十位的进位

    // 进位必须由"当前状态"组合译出，个位和十位才会在同一个 1Hz 沿一起翻转。
    // 原代码用寄存型 rco 级联，十位会晚一个周期，显示成 09 -> 00 -> 11(10 被吞掉)。
    // 这里带上 start_pause 是必须的：否则暂停在个位=9 时，十位会被使能而偷偷进位。
    assign carry = start_pause & (ones == 4'd9);

    // 100MHz -> 1Hz 分频
    clk_1hz #(.CLK_FREQ(CLK_FREQ)) u_div (
        .clk_100m (clk_100m),
        .rst      (rst),
        .clk_1hz  (clk_1hz)
    );

    // 个位 0~9
    counter #(.LIMIT(10)) u_ones (
        .clk (clk_1hz),
        .rst (rst),
        .en  (start_pause),
        .Q   (ones),
        .rco ()
    );

    // 十位 0~5，回卷(59 -> 00)时 rco 拉高，正好驱动提示 LED
    counter #(.LIMIT(6)) u_tens (
        .clk (clk_1hz),
        .rst (rst),
        .en  (carry),
        .Q   (tens),
        .rco (led_tip)
    );

    // 两位数码管扫描显示
    scan_2dig u_scan (
        .clk_100m (clk_100m),
        .rst      (rst),
        .dis0     (ones),
        .dis1     (tens),
        .seg_an   (AN),
        .seg_hex  (seg)
    );
endmodule

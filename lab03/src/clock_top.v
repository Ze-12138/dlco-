`timescale 1ns / 1ps
//=====================================================================
//  Lab3.2 : NexysA7-100T 多功能数字电子钟
//
//  功能：
//    1. 走时     显示 时-分-秒，00:00:00 ~ 23:59:59
//    2. 调时     可以调 时 / 分 / 秒，被调的两位闪烁提示
//    3. 闹钟     到设定时间 LED 以 2Hz 闪烁，持续约 10 秒后自动停止
//    4. 秒表     百分之一秒精度，可暂停 / 从暂停处继续 / 清零
//
//  全部用 16 个拨码开关操作（不使用按键），SW15 兼作复位。
//  开发板上电后 FPGA 内部寄存器初值都是 0，按需要拨一下 SW15 复位即可。
//
//  ------------------------- 拨码开关功能表 -------------------------
//    SW[1:0]  模式选择   00 = 走时   01 = 调时   10 = 调闹钟   11 = 秒表
//    SW[3:2]  调整位     00 = 时     01 = 分     10 = 秒       11 = 不调
//    SW[4]    加 (+)     拨上去 +1；保持 0.5 秒后以 10 次/秒连发
//    SW[5]    减 (-)     同上；与 SW4 同时拨上去时"加"优先
//    SW[6]    闹钟开关   1 = 闹钟允许响铃，0 = 关闭（拨回 0 会立即停响）
//    SW[7]    秒表 走/停 1 = 计时，0 = 暂停并保持当前值
//    SW[8]    秒表 清零  1 = 清零（优先于 SW7）
//    SW[15]   复位       1 = 复位，走时回到 00:00:00、闹钟回到 07:00:00
//    SW[14:9] 未使用
//
//  --------------------------- LED 功能表 ---------------------------
//    LED[0]     当前是"走时"模式
//    LED[1]     当前是"调时"模式
//    LED[2]     当前是"调闹钟"模式
//    LED[3]     当前是"秒表"模式
//    LED[5:4]   正在调整哪一位（00 时 / 01 分 / 10 秒）
//    LED[6]     闹钟开关已打开
//    LED[7]     秒表正在计时
//    LED[15]    闹钟响铃中，2Hz 闪烁
//
//  ------------------------- 数码管显示内容 -------------------------
//    8 位数码管，左边是第 7 位、右边是第 0 位，布局固定为
//         d7 d6 - d4 d3 - d1 d0
//    走时模式   时十 时个 - 分十 分个 - 秒十 秒个
//    调时模式   同上显示当前时间，被调的两位闪烁，并点亮该两位的小数点
//    调闹钟     显示闹钟时间，被调的两位闪烁
//    秒表模式   分十 分个 - 秒十 秒个 - 百分秒十 百分秒个
//
//  调时模式下会暂停走时，方便把时间精确对准；切回走时模式后继续走。
//  这是唯一会影响走时的地方，调闹钟 / 看秒表都不会影响走时。
//
//  CLK_FREQ 是参数，testbench 会把它改小以加速仿真。
//=====================================================================
module clock_top #(
    parameter integer CLK_FREQ = 100_000_000    // 系统时钟频率(Hz)
)(
    input             clk_100m,     // E3, 板上 100MHz 晶振
    input      [15:0] SW,           // 拨码开关
    output     [15:0] LED,          // LED
    output     [7:0]  An,           // 数码管位选，低有效
    output     [7:0]  F             // 数码管段选 {dp,g,f,e,d,c,b,a}，低有效
);
    //====================== 复位 ======================
    // SW[15] 直接当复位用：先打两拍同步，再作为全局同步复位。
    // 这里不像其它开关那样做长计数消抖——复位即使抖动几下也只是多重复位几次，
    // 没有副作用；而复位如果延迟 10ms 生效反而会让上电行为变得不好理解。
    reg [1:0] rst_sync;
    always @(posedge clk_100m) begin
        rst_sync <= {rst_sync[0], SW[15]};
    end
    wire rst = rst_sync[1];

    //====================== 开关输入调理 ======================
    // SW[14:0] 每个都过一遍两级同步 + 消抖，得到干净的电平和边沿
    wire [14:0] sw;

    genvar i;
    generate
        for (i = 0; i < 15; i = i + 1) begin : g_sw_clean
            sw_clean #(
                .DEBOUNCE_CYC (CLK_FREQ / 100)      // 10ms
            ) u_sw_clean (
                .clk    (clk_100m),
                .rst    (rst),
                .sw_raw (SW[i]),
                .sw     (sw[i]),
                .rise   (),
                .fall   ()
            );
        end
    endgenerate

    //====================== 时基 ======================
    wire tick_1hz;
    wire tick_100hz;
    wire blink;         // 2Hz 方波

    tick_gen #(
        .CLK_FREQ (CLK_FREQ)
    ) u_tick (
        .clk        (clk_100m),
        .rst        (rst),
        .tick_1hz   (tick_1hz),
        .tick_100hz (tick_100hz),
        .blink_2hz  (blink)
    );

    //====================== 开关功能分配 ======================
    wire [1:0] mode    = sw[1:0];   // 00 走时 01 调时 10 调闹钟 11 秒表
    wire [1:0] adj_sel = sw[3:2];   // 00 时   01 分   10 秒
    wire       sw_inc  = sw[4];     // 加
    wire       sw_dec  = sw[5];     // 减
    wire       sw_alarm= sw[6];     // 闹钟开关
    wire       sw_run  = sw[7];     // 秒表 走/停
    wire       sw_clr  = sw[8];     // 秒表 清零

    //====================== 调整脉冲（单发 + 长按连发）======================
    wire inc_pulse, dec_pulse;

    auto_repeat #(
        .DELAY_CYC (CLK_FREQ / 2),      // 0.5s 后开始连发
        .RATE_CYC  (CLK_FREQ / 10)      // 10 次/秒
    ) u_inc (
        .clk   (clk_100m),
        .rst   (rst),
        .en    (sw_inc),
        .pulse (inc_pulse)
    );

    auto_repeat #(
        .DELAY_CYC (CLK_FREQ / 2),
        .RATE_CYC  (CLK_FREQ / 10)
    ) u_dec (
        .clk   (clk_100m),
        .rst   (rst),
        .en    (sw_dec),
        .pulse (dec_pulse)
    );

    wire adj_inc = inc_pulse;
    wire adj_dec = dec_pulse & ~sw_inc;     // 加和减同时拨上去时"加"优先

    // 只有在"调时"或"调闹钟"模式下调整才生效
    wire adj_inc_time  = adj_inc & (mode == 2'b01);
    wire adj_dec_time  = adj_dec & (mode == 2'b01);
    wire adj_inc_alarm = adj_inc & (mode == 2'b10);
    wire adj_dec_alarm = adj_dec & (mode == 2'b10);

    //====================== 当前时间 ======================
    // 调时模式下暂停走时，方便把时间对准
    wire clk_run      = (mode != 2'b01);
    wire tick_1hz_run = tick_1hz & clk_run;

    wire [4:0] hour;
    wire [5:0] min, sec;

    time_counter #(
        .HOUR_MAX  (23),
        .MIN_MAX   (59),
        .SEC_MAX   (59),
        .HOUR_INIT (0)              // 复位后 00:00:00
    ) u_time (
        .clk     (clk_100m),
        .rst     (rst),
        .tick_1hz(tick_1hz_run),
        .adj_inc (adj_inc_time),
        .adj_dec (adj_dec_time),
        .adj_sel (adj_sel),
        .hour    (hour),
        .min     (min),
        .sec     (sec)
    );

    //====================== 闹钟时间 ======================
    // tick_1hz 接 0：闹钟时间不会自己走，只能靠 adj_inc/adj_dec 改
    wire [4:0] a_hour;
    wire [5:0] a_min, a_sec;

    time_counter #(
        .HOUR_MAX  (23),
        .MIN_MAX   (59),
        .SEC_MAX   (59),
        .HOUR_INIT (7)              // 复位后 07:00:00
    ) u_alarm_time (
        .clk     (clk_100m),
        .rst     (rst),
        .tick_1hz(1'b0),
        .adj_inc (adj_inc_alarm),
        .adj_dec (adj_dec_alarm),
        .adj_sel (adj_sel),
        .hour    (a_hour),
        .min     (a_min),
        .sec     (a_sec)
    );

    //====================== 闹钟响铃 ======================
    wire ringing;

    alarm_ctrl #(
        .RING_SEC (10)
    ) u_alarm (
        .clk     (clk_100m),
        .rst     (rst),
        .en      (sw_alarm),
        .tick_1hz(tick_1hz),
        .hour    (hour),
        .min     (min),
        .sec     (sec),
        .a_hour  (a_hour),
        .a_min   (a_min),
        .a_sec   (a_sec),
        .ringing (ringing)
    );

    //====================== 秒表 ======================
    wire [6:0] w_min;
    wire [5:0] w_sec;
    wire [6:0] w_cs;

    stopwatch u_stopwatch (
        .clk        (clk_100m),
        .rst        (rst),
        .tick_100hz (tick_100hz),
        .run        (sw_run),
        .clr        (sw_clr),
        .min        (w_min),
        .sec        (w_sec),
        .cs         (w_cs)
    );

    //====================== 二进制 -> 两位 BCD ======================
    // 用一串条件减法实现，综合出来是纯组合逻辑的 LUT，不会引入除法器。
    // 输入范围 0~99（小时 0~23、分秒 0~59、秒表的百分秒 0~99 都满足）。
    function [7:0] b2bcd;
        input [6:0] v;
        reg   [6:0] r;
        begin
            r = v;
            if      (r >= 7'd90) begin b2bcd[7:4] = 4'd9; r = r - 7'd90; end
            else if (r >= 7'd80) begin b2bcd[7:4] = 4'd8; r = r - 7'd80; end
            else if (r >= 7'd70) begin b2bcd[7:4] = 4'd7; r = r - 7'd70; end
            else if (r >= 7'd60) begin b2bcd[7:4] = 4'd6; r = r - 7'd60; end
            else if (r >= 7'd50) begin b2bcd[7:4] = 4'd5; r = r - 7'd50; end
            else if (r >= 7'd40) begin b2bcd[7:4] = 4'd4; r = r - 7'd40; end
            else if (r >= 7'd30) begin b2bcd[7:4] = 4'd3; r = r - 7'd30; end
            else if (r >= 7'd20) begin b2bcd[7:4] = 4'd2; r = r - 7'd20; end
            else if (r >= 7'd10) begin b2bcd[7:4] = 4'd1; r = r - 7'd10; end
            else                      b2bcd[7:4] = 4'd0;
            b2bcd[3:0] = r[3:0];        // 减完一定小于 10
        end
    endfunction

    localparam [3:0] CH_DASH = 4'hA;    // 显示码：'-'
    localparam [3:0] CH_OFF  = 4'hF;    // 显示码：熄灭

    // 当前时间
    wire [7:0] t_h = b2bcd({2'b00, hour});
    wire [7:0] t_m = b2bcd({1'b0,  min });
    wire [7:0] t_s = b2bcd({1'b0,  sec });
    // 闹钟时间
    wire [7:0] a_h = b2bcd({2'b00, a_hour});
    wire [7:0] a_m = b2bcd({1'b0,  a_min });
    wire [7:0] a_s = b2bcd({1'b0,  a_sec });
    // 秒表
    wire [7:0] w_m = b2bcd(w_min);
    wire [7:0] w_s = b2bcd({1'b0, w_sec});
    wire [7:0] w_c = b2bcd(w_cs);

    //====================== 显示内容合成 ======================
    // 被调整的那两位：位置码（供闪烁和小数点复用）
    //   bit7 bit6 | bit5 bit4 | bit3 bit2 | bit1 bit0
    //     时十 时个 |  分十 分个 | '-'  '-'  |  秒十 秒个
    //   注意分隔符 '-' 占的是第 5 位和第 2 位
    reg [7:0] blink_mask;
    always @(*) begin
        case (adj_sel)
            2'b00:   blink_mask = 8'b1100_0000;     // 时：第 7、6 位
            2'b01:   blink_mask = 8'b0001_1000;     // 分：第 4、3 位
            2'b10:   blink_mask = 8'b0000_0011;     // 秒：第 1、0 位
            default: blink_mask = 8'b0000_0000;
        endcase
    end

    // 调时 / 调闹钟时，用小数点标出正在调的是哪两位
    wire [7:0] dp_sel = ((mode == 2'b01) || (mode == 2'b10)) ? blink_mask : 8'b0000_0000;

    reg  [31:0] disp;
    reg  [7:0]  dig_en;

    always @(*) begin
        case (mode)
            //---- 走时：显示当前时间，全部常亮 ----
            2'b00: begin
                disp   = {t_h, CH_DASH, t_m, CH_DASH, t_s};
                dig_en = 8'b1111_1111;
            end

            //---- 调时：显示当前时间，被调的两位跟着 2Hz 闪 ----
            2'b01: begin
                disp   = {t_h, CH_DASH, t_m, CH_DASH, t_s};
                dig_en = blink ? 8'b1111_1111 : ~blink_mask;
            end

            //---- 调闹钟：显示闹钟时间，被调的两位跟着 2Hz 闪 ----
            2'b10: begin
                disp   = {a_h, CH_DASH, a_m, CH_DASH, a_s};
                dig_en = blink ? 8'b1111_1111 : ~blink_mask;
            end

            //---- 秒表：分 - 秒 - 百分秒 ----
            2'b11: begin
                disp   = {w_m, CH_DASH, w_s, CH_DASH, w_c};
                dig_en = 8'b1111_1111;
            end

            default: begin
                disp   = {CH_OFF, CH_OFF, CH_DASH, CH_OFF, CH_OFF, CH_DASH, CH_OFF, CH_OFF};
                dig_en = 8'b1111_1111;
            end
        endcase
    end

    //====================== 数码管扫描输出 ======================
    disp_mux #(
        .SCAN_DIV (CLK_FREQ / 1000)     // 每位 1ms，8 位一轮 8ms -> 刷新率 125Hz
    ) u_disp (
        .clk    (clk_100m),
        .rst    (rst),
        .disp   (disp),
        .dig_en (dig_en),
        .dp     (dp_sel),
        .An     (An),
        .F      (F)
    );

    //====================== LED ======================
    assign LED[3:0]  = {mode == 2'b11, mode == 2'b10, mode == 2'b01, mode == 2'b00};
    assign LED[5:4]  = ((mode == 2'b01) || (mode == 2'b10)) ? adj_sel : 2'b00;
    assign LED[6]    = sw_alarm;
    assign LED[7]    = sw_run & ~sw_clr;
    assign LED[14:8] = 7'b0;
    assign LED[15]   = ringing & blink;     // 闹铃：2Hz 闪烁

endmodule

`timescale 1ns / 1ps
//=====================================================================
//  time_counter : 时/分/秒 计数器（可走时、可加减调整）
//
//  这个模块被例化两次：
//    - 当前时间：tick_1hz 接 1Hz 使能，会自己走
//    - 闹钟时间：tick_1hz 接 0，只受 adj_inc / adj_dec 控制
//
//  adj_sel : 00 = 调"时"  01 = 调"分"  10 = 调"秒"  11 = 不调
//  adj_inc / adj_dec : 单周期脉冲，来自 auto_repeat
//
//  进位/借位是级联的，和真实时钟行为一致：
//    - 调"秒"时若秒从 59 加到 00，分会跟着 +1；分也从 59 到 00 时还会进位到时
//    - 调"分"时若分从 59 加到 00，时会跟着 +1
//    - 调"时"时只动时，不影响分秒
//  减法的借位同理（00 减 1 会向高位借位）。
//
//  内部用二进制存储（加减和回绕用二进制最省事），显示时再转 BCD。
//  二进制转 BCD 放在顶层用条件减法实现，综合出来是纯组合逻辑，没有除法器。
//=====================================================================
module time_counter #(
    parameter integer HOUR_MAX  = 23,   // 小时上限（到顶再 +1 回 0）
    parameter integer MIN_MAX   = 59,   // 分钟上限
    parameter integer SEC_MAX   = 59,   // 秒上限
    parameter integer HOUR_INIT = 0     // 复位后的小时值（闹钟实例用 7）
)(
    input             clk,
    input             rst,          // 同步复位，高有效
    input             tick_1hz,     // 正常走时使能
    input             adj_inc,      // 调整 +1 脉冲
    input             adj_dec,      // 调整 -1 脉冲
    input      [1:0]  adj_sel,      // 调整哪一位
    output reg [4:0]  hour,         // 0 ~ HOUR_MAX
    output reg [5:0]  min,          // 0 ~ MIN_MAX
    output reg [5:0]  sec           // 0 ~ SEC_MAX
);
    localparam [4:0] HOUR_TOP = HOUR_MAX;
    localparam [5:0] MIN_TOP  = MIN_MAX;
    localparam [5:0] SEC_TOP  = SEC_MAX;
    localparam [4:0] H_INIT   = HOUR_INIT;

    wire sel_h = (adj_sel == 2'b00);    // 正在调"时"
    wire sel_m = (adj_sel == 2'b01);    // 正在调"分"
    wire sel_s = (adj_sel == 2'b10);    // 正在调"秒"

    wire sec_at_top = (sec == SEC_TOP);     // 秒到顶（59）
    wire sec_at_bot = (sec == 6'd0);        // 秒到底（00）
    wire min_at_top = (min == MIN_TOP);
    wire min_at_bot = (min == 6'd0);

    // ---- 秒 ----
    // 正常走时会 +1；调整模式下只有选中"秒"才受 adj 影响
    wire inc_sec = tick_1hz | (adj_inc & sel_s);
    wire dec_sec = adj_dec & sel_s;

    // ---- 分 ----
    // 三种来源：正常走时且秒进位 / 直接调分 / 调秒时秒溢出产生的进位
    wire inc_min = (tick_1hz & sec_at_top)
                 | (adj_inc & sel_m)
                 | (adj_inc & sel_s & sec_at_top);
    wire dec_min = (adj_dec & sel_m)
                 | (adj_dec & sel_s & sec_at_bot);

    // ---- 时 ----
    wire inc_hour = (tick_1hz & sec_at_top & min_at_top)
                  | (adj_inc & sel_h)
                  | (adj_inc & sel_m & min_at_top)
                  | (adj_inc & sel_s & sec_at_top & min_at_top);
    wire dec_hour = (adj_dec & sel_h)
                  | (adj_dec & sel_m & min_at_bot)
                  | (adj_dec & sel_s & sec_at_bot & min_at_bot);

    always @(posedge clk) begin
        if (rst) begin
            hour <= H_INIT;
            min  <= 6'd0;
            sec  <= 6'd0;
        end
        else begin
            if (inc_sec) begin
                sec <= sec_at_top ? 6'd0 : sec + 1'b1;
            end
            else if (dec_sec) begin
                sec <= sec_at_bot ? SEC_TOP : sec - 1'b1;
            end

            if (inc_min) begin
                min <= min_at_top ? 6'd0 : min + 1'b1;
            end
            else if (dec_min) begin
                min <= min_at_bot ? MIN_TOP : min - 1'b1;
            end

            if (inc_hour) begin
                hour <= (hour == HOUR_TOP) ? 5'd0 : hour + 1'b1;
            end
            else if (dec_hour) begin
                hour <= (hour == 5'd0) ? HOUR_TOP : hour - 1'b1;
            end
        end
    end
endmodule

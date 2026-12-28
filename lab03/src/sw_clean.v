`timescale 1ns / 1ps
//=====================================================================
//  sw_clean : 拨码开关输入调理
//  异步开关 -> 两级同步器 -> 计数消抖 -> 干净电平 + 上/下降沿
//
//  为什么需要它：
//  1) 拨码开关是异步输入，直接进触发器会有亚稳态风险，必须先打两拍；
//  2) 机械开关在拨动的瞬间会抖动，直接做边沿检测会一次拨动产生好几个
//     脉冲（调时间时会一次跳好几个数），所以要用"连续稳定 N 个周期才认可"
//     的方式消抖。
//  3) 输出 sw / rise / fall 全都在 100MHz 时钟域内，后续逻辑可以放心使用。
//
//  DEBOUNCE_CYC 是参数，testbench 改小即可加速仿真。
//=====================================================================
module sw_clean #(
    parameter integer DEBOUNCE_CYC = 1_000_000    // 10ms @100MHz
)(
    input      clk,
    input      rst,
    input      sw_raw,      // 异步输入（直接连到拨码开关）
    output reg sw,          // 消抖后的电平
    output reg rise,        // 上升沿脉冲，1 个时钟周期宽
    output reg fall         // 下降沿脉冲，1 个时钟周期宽
);
    reg [1:0]  sync;        // 两级同步寄存器
    reg [31:0] cnt;

    always @(posedge clk) begin
        if (rst) begin
            sync <= 2'b00;
            cnt  <= 32'd0;
            sw   <= 1'b0;
            rise <= 1'b0;
            fall <= 1'b0;
        end
        else begin
            sync <= {sync[0], sw_raw};   // 打两拍，消除亚稳态

            rise <= 1'b0;                // 默认无沿，下面条件成立时才置起
            fall <= 1'b0;

            if (sync[1] != sw) begin
                // 输入和当前稳定值不一样：必须连续保持 DEBOUNCE_CYC 个
                // 周期才认可这次变化，中途抖动回去就重新计时
                if (cnt == DEBOUNCE_CYC - 1) begin
                    cnt  <= 32'd0;
                    sw   <= sync[1];
                    rise <=  sync[1];    // 变成 1 -> 上升沿
                    fall <= ~sync[1];    // 变成 0 -> 下降沿
                end
                else begin
                    cnt <= cnt + 1'b1;
                end
            end
            else begin
                cnt <= 32'd0;            // 已经一致，计时器清零
            end
        end
    end
endmodule

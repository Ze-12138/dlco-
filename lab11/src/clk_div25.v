`timescale 1ns / 1ps
//=====================================================================
//  clk_div25 : 100MHz -> 25MHz 分频（VGA 像素时钟）
//
//  每个 100MHz 周期计数器加 1，计到 1 时翻转输出，因此输出周期
//  是输入周期的 4 倍，即 25MHz。输出经过 BUFG 进全局时钟网络。
//
//  与实验七的版本相比，这里的分频器是**自由运行**的：复位信号不再
//  把分频器按住。原因有两个：
//    1. 复位按钮按下时 VGA 像素时钟不应停掉，显示器可以继续保持同步；
//    2. 仿真时 pclk 由这个分频器产生，如果复位期间 pclk 停振，
//       pclk 域的 vga_ctrl / char_disp 就永远看不到复位沿，寄存器
//       会停在 X。自由运行后，复位脉冲能被 pclk 正常采样。
//
//  上电时 cnt / clk_div 由 GSR 置为初值 0，无需复位。
//=====================================================================
module clk_div25 (
    input  wire clk_in,     // 100MHz
    input  wire rst,        // 保留端口；分频器自由运行，不使用
    output wire clk_out     // 25MHz
);

    reg [1:0] cnt;          // 0,1,0,1,...
    reg       clk_div;      // 分频输出

    // 上电初值：FPGA 配置后从 0 开始分频
    initial begin
        cnt     = 2'd0;
        clk_div = 1'b0;
    end

    always @(posedge clk_in) begin
        if (cnt == 2'd1) begin
            cnt     <= 2'd0;
            clk_div <= ~clk_div;        // 每 4 个 100MHz 周期翻转一次
        end
        else begin
            cnt <= cnt + 2'd1;
        end
    end

    // 分频输出送全局时钟缓冲
    BUFG u_bufg (
        .I (clk_div),
        .O (clk_out)
    );

endmodule

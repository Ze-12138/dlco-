`timescale 1ns / 1ps
//=====================================================================
//  char_disp : 字符显示流水线（含光标叠加与滚屏偏移）
//
//  输入是 VGA 控制器给出的当前扫描坐标 (h_addr, v_addr) 与同步信号，
//  输出该像素的颜色。整个查表过程分三级流水：
//
//    第 0 级（组合）  h_addr / v_addr  ->  (row, col)，字符内坐标 (line, x)
//    第 1 级（同步读）字符显存 32x70   ->  当前字符的 ASCII 码
//    第 2 级（同步读）字模 ROM 256x16x9 -> 当前字符该行的 9bit 点阵
//    输出           取出第 x 个点：1 -> 白色，0 -> 黑色
//
//  滚屏偏移 top_row：逻辑第 0 行对应物理行 top_row，显示地址用
//  (top_row + row) mod 32 计算。term_ctrl 只需改 top_row，不必搬显存。
//
//  光标：term_ctrl 给出逻辑光标 (cursor_row, cursor_col)，显示时在
//  该字符格最左边两个像素上叠加一条闪烁竖线。闪烁时把原像素取反，
//  这样黑底白字和白底黑字都看得见。闪烁位由 BLINK_BIT 选择，默认
//  23（25MHz 下约 0.34s 翻转一次）；testbench 可以改小以便仿真。
//
//  为什么要流水：
//    25MHz 像素时钟下一个像素只有 40ns，而"算地址 -> 读显存 -> 读字模"
//    是两次同步存储器访问，不可能在一个周期内完成。把地址、坐标、
//    同步信号一起打两拍，既保证吞吐率，又让 RGB 与同步信号对齐。
//=====================================================================
module char_disp #(
    parameter integer COLS      = 70,
    parameter integer ADDR_W    = 12,
    parameter integer BLINK_BIT = 23
)(
    input  wire                  pclk,        // 25MHz 像素时钟
    input  wire                  rst,         // 同步复位

    //---- 来自 vga_ctrl 的扫描坐标 ----
    input  wire [9:0]            h_addr,      // 有效区内 1~640
    input  wire [8:0]            v_addr,      // 有效区内 0~479
    input  wire                  hsync,
    input  wire                  vsync,
    input  wire                  valid,

    //---- 来自 term_ctrl 的光标与滚屏偏移（100MHz 侧）----
    input  wire [4:0]            cursor_row,  // 逻辑行 0~29
    input  wire [6:0]            cursor_col,  // 列 0~69
    input  wire [4:0]            top_row,     // 逻辑第 0 行的物理行

    //---- 字符显存写口（100MHz 侧，来自 term_ctrl）----
    input  wire                  wclk,
    input  wire                  we,
    input  wire [ADDR_W-1:0]     waddr,
    input  wire [7:0]            wdata,

    //---- 对齐后的 VGA 输出 ----
    output wire                  vga_hs,
    output wire                  vga_vs,
    output wire [11:0]           vga_data     // {R[3:0], G[3:0], B[3:0]}
);

    //=================================================================
    // 一、光标 / 滚屏偏移的跨时钟同步（100MHz -> 25MHz）
    //    这些信号只在按键或滚屏时变化，用两级寄存器同步即可。
    //=================================================================
    reg [4:0] crow_meta, crow_sync;
    reg [6:0] ccol_meta, ccol_sync;
    reg [4:0] top_meta,  top_sync;

    always @(posedge pclk) begin
        crow_meta <= cursor_row;
        crow_sync <= crow_meta;
        ccol_meta <= cursor_col;
        ccol_sync <= ccol_meta;
        top_meta  <= top_row;
        top_sync  <= top_meta;
    end

    //=================================================================
    // 二、坐标分解
    //=================================================================
    // 除以 9 的快速算法：h/9 ≈ (h*57)>>9，误差最多 1，再用乘法回代修正。
    wire [15:0] h_x57       = h_addr * 16'd57;
    wire [9:0]  col_est     = h_x57 >> 9;
    wire [9:0]  col_est_x9  = col_est * 10'd9;
    wire        col_ok      = (col_est_x9 <= {2'b00, h_addr});
    wire [9:0]  col         = col_ok ? col_est : (col_est - 10'd1);
    wire [9:0]  col_x9      = col_ok ? col_est_x9 : (col_est_x9 - 10'd9);
    wire [9:0]  x_in_full   = {2'b00, h_addr} - col_x9;   // 0~8
    wire [3:0]  x_in        = x_in_full[3:0];

    wire [4:0]  row         = v_addr[8:4];      // 逻辑字符行 0~29
    wire [3:0]  line        = v_addr[3:0];      // 字符内第几行 0~15

    // 逻辑行 -> 物理行（32 行循环），再乘 70 加列
    wire [4:0]  phys_row    = top_sync + row;
    wire [ADDR_W-1:0] text_addr = phys_row * COLS + col[6:0];

    //=================================================================
    // 三、流水寄存器
    //=================================================================
    reg         v0,  hs0, vs0;
    reg  [3:0]  x0,  line0;
    reg  [4:0]  row0;
    reg  [6:0]  col0;

    reg         v1,  hs1, vs1;
    reg  [3:0]  x1;
    reg  [4:0]  row1;
    reg  [6:0]  col1;

    // 光标闪烁计数器：默认选 bit23，25MHz 下约 0.34s 翻转一次
    reg [23:0]  blink_cnt;

    always @(posedge pclk) begin
        if (rst)
            blink_cnt <= 24'd0;
        else
            blink_cnt <= blink_cnt + 24'd1;
    end

    wire blink_on = blink_cnt[BLINK_BIT];

    //=================================================================
    // 四、显存与字模 ROM
    //=================================================================
    wire [7:0]  ascii;
    wire [11:0] font_line;

    char_ram #(
        .ADDR_W(ADDR_W)
    ) u_text_mem (
        .wclk  (wclk),
        .we    (we),
        .waddr (waddr),
        .wdata (wdata),
        .rclk  (pclk),
        .raddr (text_addr),
        .rdata (ascii)
    );

    // 第 1 级流水送来的 line 与显存读出的 ascii 拼成字模地址
    font_rom u_font (
        .clk  (pclk),
        .addr ({ascii, line0}),
        .data (font_line)
    );

    //=================================================================
    // 五、两级流水寄存器
    //=================================================================
    always @(posedge pclk) begin
        if (rst) begin
            v0 <= 1'b0;  hs0 <= 1'b0;  vs0 <= 1'b0;
            x0 <= 4'd0;  line0 <= 4'd0; row0 <= 5'd0; col0 <= 7'd0;
            v1 <= 1'b0;  hs1 <= 1'b0;  vs1 <= 1'b0;
            x1 <= 4'd0;  row1 <= 5'd0;  col1 <= 7'd0;
        end
        else begin
            //---- 第 0 级：锁存当前像素的坐标与同步信号 ----
            v0    <= valid;
            hs0   <= hsync;
            vs0   <= vsync;
            x0    <= x_in;
            line0 <= line;
            row0  <= row;
            col0  <= col[6:0];

            //---- 第 1 级：再延迟一拍 ----
            v1    <= v0;
            hs1   <= hs0;
            vs1   <= vs0;
            x1    <= x0;
            row1  <= row0;
            col1  <= col0;
        end
    end

    //=================================================================
    // 六、像素输出与光标叠加
    //=================================================================
    assign vga_hs = hs1;
    assign vga_vs = vs1;

    wire pixel_raw   = font_line[x1];               // bit0 是最左点
    wire cursor_here = (row1 == crow_sync) &&
                       (col1 == ccol_sync) &&
                       (x1 < 4'd2);                 // 竖线宽 2 像素
    wire pixel_on    = cursor_here ? (pixel_raw ^ blink_on)
                                   : pixel_raw;

    assign vga_data = (v1 && (col1 < COLS))
                      ? (pixel_on ? 12'h0F0 : 12'h012)   // 黑底白字
                      : 12'h000;

endmodule

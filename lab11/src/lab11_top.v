`timescale 1ns / 1ps
//=====================================================================
//  lab11_top : 实验十一 字符输入界面（Nexys A7-100T 上板顶层）
//
//  系统结构：
//
//    PS/2 键盘 --> ps2_keyboard --> kbd_proc --> term_ctrl
//                                                  |  写口(100MHz)
//                                                  v
//                                            char_ram (30x70 字符)
//                                                  ^  读口(25MHz)
//    100MHz --> clk_div25 --> 25MHz --> vga_ctrl --> char_disp --> VGA
//                                          |            ^
//                                          +--坐标------+
//                                                       |
//                                                  font_rom (16x9 点阵)
//
//  两块存储器都用同步读，char_disp 里把坐标和同步信号一起打两拍，
//  使 RGB 与 hsync/vsync/valid 对齐后再送 VGA 接口。
//
//  上电后显存初值由 char_init.txt 给出，屏幕显示欢迎信息；敲键盘
//  即可在光标处回显字符，回车换行，行满自动换行，按住按键连续输出。
//=====================================================================
module lab11_top (
    input  wire        clk_100m,    // E3   100MHz 板载时钟
    input  wire        cpu_resetn,  // C12  红色复位按钮，低有效
    input  wire        ps2_clk,     // F4   PS/2 时钟
    input  wire        ps2_data,    // B2   PS/2 数据
    output wire [3:0]  vga_r,       // A3 B4 C5 A4
    output wire [3:0]  vga_g,       // C6 A5 B6 A6
    output wire [3:0]  vga_b,       // B7 C7 D7 D8
    output wire        vga_hs,      // B11  行同步
    output wire        vga_vs       // B12  场同步
);

    wire rst = ~cpu_resetn;

    //=================================================================
    // 一、25MHz 像素时钟
    //=================================================================
    wire pclk;

    clk_div25 u_clk25 (
        .clk_in (clk_100m),
        .rst    (rst),
        .clk_out(pclk)
    );

    //=================================================================
    // 二、PS/2 接收与键盘解析
    //=================================================================
    wire [7:0] fifo_data;
    wire       fifo_ready;
    wire       fifo_overflow;
    wire       ps2_sampling;
    wire       nextdata_n;

    ps2_keyboard u_ps2 (
        .clk       (clk_100m),
        .clrn      (cpu_resetn),
        .ps2_clk   (ps2_clk),
        .ps2_data  (ps2_data),
        .data      (fifo_data),
        .ready     (fifo_ready),
        .nextdata_n(nextdata_n),
        .overflow  (fifo_overflow),
        .sampling  (ps2_sampling)
    );

    wire [7:0] char_ascii;
    wire       char_valid;
    wire       shift_down;
    wire       ctrl_down;
    wire       key_down;
    wire       move_up, move_down, move_left, move_right;

    kbd_proc u_kbd (
        .clk       (clk_100m),
        .rst       (rst),
        .fifo_data (fifo_data),
        .fifo_ready(fifo_ready),
        .nextdata_n(nextdata_n),
        .char_ascii(char_ascii),
        .char_valid(char_valid),
        .shift_down(shift_down),
        .ctrl_down (ctrl_down),
        .key_down  (key_down),
        .move_up   (move_up),
        .move_down (move_down),
        .move_left (move_left),
        .move_right(move_right)
    );

    //=================================================================
    // 三、字符终端控制器（光标 + 显存写口 + 扩展功能）
    //=================================================================
    wire [11:0] text_we_addr;
    wire [7:0]  text_wdata;
    wire        text_we;

    wire [4:0]  cursor_row;
    wire [6:0]  cursor_col;
    wire [4:0]  text_top_row;

    term_ctrl u_term (
        .clk       (clk_100m),
        .rst       (rst),
        .char_ascii(char_ascii),
        .char_valid(char_valid),
        .move_up   (move_up),
        .move_down (move_down),
        .move_left (move_left),
        .move_right(move_right),
        .we        (text_we),
        .waddr     (text_we_addr),
        .wdata     (text_wdata),
        .cursor_row(cursor_row),
        .cursor_col(cursor_col),
        .top_row   (text_top_row)
    );

    //=================================================================
    // 四、VGA 时序控制器
    //    这里只用它产生扫描坐标和同步信号，像素颜色由 char_disp 产生。
    //=================================================================
    wire [9:0] h_addr;
    wire [8:0] v_addr;
    wire       hsync, vsync, valid;
    wire [3:0] vga_r_unused, vga_g_unused, vga_b_unused;

    vga_ctrl u_vga_ctrl (
        .pclk    (pclk),
        .reset   (rst),
        .vga_data(12'h000),
        .h_addr  (h_addr),
        .v_addr  (v_addr),
        .hsync   (hsync),
        .vsync   (vsync),
        .valid   (valid),
        .vga_r   (vga_r_unused),
        .vga_g   (vga_g_unused),
        .vga_b   (vga_b_unused)
    );

    //=================================================================
    // 五、字符显示流水线
    //=================================================================
    wire [11:0] vga_data;

    char_disp u_disp (
        .pclk      (pclk),
        .rst       (rst),
        .h_addr    (h_addr),
        .v_addr    (v_addr),
        .hsync     (hsync),
        .vsync     (vsync),
        .valid     (valid),
        .cursor_row(cursor_row),
        .cursor_col(cursor_col),
        .top_row   (text_top_row),
        .wclk      (clk_100m),
        .we        (text_we),
        .waddr     (text_we_addr),
        .wdata     (text_wdata),
        .vga_hs    (vga_hs),
        .vga_vs    (vga_vs),
        .vga_data  (vga_data)
    );

    assign vga_r = vga_data[11:8];
    assign vga_g = vga_data[7:4];
    assign vga_b = vga_data[3:0];

endmodule

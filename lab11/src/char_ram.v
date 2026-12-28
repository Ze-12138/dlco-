`timescale 1ns / 1ps
//=====================================================================
//  char_ram : 字符显存（30 x 70 = 2100 字节，按 2240 深度实现）
//
//  两套完全独立的时钟端口，用一块真正的双端口 Block RAM 实现：
//    * 写口 wclk = 100MHz：键盘/终端控制器写入 ASCII 码；
//    * 读口 rclk = 25MHz ：VGA 扫描模块按当前坐标读出 ASCII 码。
//
//  如果只用单端口 RAM，显示扫描会在每个像素都占用 RAM，键盘写入
//  就必须等待/插入气泡，严重时屏幕出现闪烁或字符错位；双端口 RAM
//  让"读显示"和"写键盘"互不阻塞，这是本实验显存设计的关键。
//
//  上电初值在 initial 块中给出：整块显存先填空格，再写入三行欢迎
//  信息。Vivado 会把这段常量初值写进 BRAM 的 INIT 属性，所以不敲
//  键盘也能在屏幕上看到预先设定好的字符（讲义"最低要求"）。
//=====================================================================
module char_ram #(
    parameter integer DEPTH     = 2240,     // 32 行 x 70 列，留一点余量
    parameter integer ADDR_W    = 12
)(
    //---- 写端口（100MHz 侧）----
    input  wire                  wclk,
    input  wire                  we,
    input  wire [ADDR_W-1:0]     waddr,
    input  wire [7:0]            wdata,

    //---- 读端口（25MHz VGA 侧）----
    input  wire                  rclk,
    input  wire [ADDR_W-1:0]     raddr,
    output reg  [7:0]            rdata
);

    // ram_style 提示综合器用 Block RAM 实现，不要拆成 LUTRAM
    (* ram_style = "block" *) reg [7:0] mem [0:DEPTH-1];

    //-----------------------------------------------------------------
    // 上电初始化：先全填空格（0x20），再写欢迎信息
    //   显存布局：地址 = row*70 + col，屏幕共 30 行 x 70 列
    //-----------------------------------------------------------------
    integer i;
    initial begin
        for (i = 0; i < DEPTH; i = i + 1)
            mem[i] = 8'h20;

        //---- 第 0 行: "  Digital Logic and Computer Organization" ----
        mem[2]  = 8'h44;    // D
        mem[3]  = 8'h69;    // i
        mem[4]  = 8'h67;    // g
        mem[5]  = 8'h69;    // i
        mem[6]  = 8'h74;    // t
        mem[7]  = 8'h61;    // a
        mem[8]  = 8'h6C;    // l
        mem[10] = 8'h4C;    // L
        mem[11] = 8'h6F;    // o
        mem[12] = 8'h67;    // g
        mem[13] = 8'h69;    // i
        mem[14] = 8'h63;    // c
        mem[16] = 8'h61;    // a
        mem[17] = 8'h6E;    // n
        mem[18] = 8'h64;    // d
        mem[20] = 8'h43;    // C
        mem[21] = 8'h6F;    // o
        mem[22] = 8'h6D;    // m
        mem[23] = 8'h70;    // p
        mem[24] = 8'h75;    // u
        mem[25] = 8'h74;    // t
        mem[26] = 8'h65;    // e
        mem[27] = 8'h72;    // r
        mem[29] = 8'h4F;    // O
        mem[30] = 8'h72;    // r
        mem[31] = 8'h67;    // g
        mem[32] = 8'h61;    // a
        mem[33] = 8'h6E;    // n
        mem[34] = 8'h69;    // i
        mem[35] = 8'h7A;    // z
        mem[36] = 8'h61;    // a
        mem[37] = 8'h74;    // t
        mem[38] = 8'h69;    // i
        mem[39] = 8'h6F;    // o
        mem[40] = 8'h6E;    // n

        //---- 第 1 行: "  Lab 11 - Character Input Interface" ----
        mem[72] = 8'h4C;    // L
        mem[73] = 8'h61;    // a
        mem[74] = 8'h62;    // b
        mem[76] = 8'h31;    // 1
        mem[77] = 8'h31;    // 1
        mem[79] = 8'h2D;    // -
        mem[81] = 8'h43;    // C
        mem[82] = 8'h68;    // h
        mem[83] = 8'h61;    // a
        mem[84] = 8'h72;    // r
        mem[85] = 8'h61;    // a
        mem[86] = 8'h63;    // c
        mem[87] = 8'h74;    // t
        mem[88] = 8'h65;    // e
        mem[89] = 8'h72;    // r
        mem[91] = 8'h49;    // I
        mem[92] = 8'h6E;    // n
        mem[93] = 8'h70;    // p
        mem[94] = 8'h75;    // u
        mem[95] = 8'h74;    // t
        mem[97] = 8'h49;    // I
        mem[98] = 8'h6E;    // n
        mem[99] = 8'h74;    // t
        mem[100] = 8'h65;   // e
        mem[101] = 8'h72;   // r
        mem[102] = 8'h66;   // f
        mem[103] = 8'h61;   // a
        mem[104] = 8'h63;   // c
        mem[105] = 8'h65;   // e

        //---- 第 3 行: "  Type on the PS/2 keyboard, Enter for a new line." ----
        mem[212] = 8'h54;   // T
        mem[213] = 8'h79;   // y
        mem[214] = 8'h70;   // p
        mem[215] = 8'h65;   // e
        mem[217] = 8'h6F;   // o
        mem[218] = 8'h6E;   // n
        mem[220] = 8'h74;   // t
        mem[221] = 8'h68;   // h
        mem[222] = 8'h65;   // e
        mem[224] = 8'h50;   // P
        mem[225] = 8'h53;   // S
        mem[226] = 8'h2F;   // /
        mem[227] = 8'h32;   // 2
        mem[229] = 8'h6B;   // k
        mem[230] = 8'h65;   // e
        mem[231] = 8'h79;   // y
        mem[232] = 8'h62;   // b
        mem[233] = 8'h6F;   // o
        mem[234] = 8'h61;   // a
        mem[235] = 8'h72;   // r
        mem[236] = 8'h64;   // d
        mem[237] = 8'h2C;   // ,
        mem[239] = 8'h45;   // E
        mem[240] = 8'h6E;   // n
        mem[241] = 8'h74;   // t
        mem[242] = 8'h65;   // e
        mem[243] = 8'h72;   // r
        mem[245] = 8'h66;   // f
        mem[246] = 8'h6F;   // o
        mem[247] = 8'h72;   // r
        mem[249] = 8'h61;   // a
        mem[251] = 8'h6E;   // n
        mem[252] = 8'h65;   // e
        mem[253] = 8'h77;   // w
        mem[255] = 8'h6C;   // l
        mem[256] = 8'h69;   // i
        mem[257] = 8'h6E;   // n
        mem[258] = 8'h65;   // e
        mem[259] = 8'h2E;   // .

        //---- 可输入行（物理第 5~29 行）的行首命令提示符 "> " ----
        //    每行 70 个字符，第 0 列写 '>'，第 1 列保持空格
        for (i = 5; i < 30; i = i + 1)
            mem[i * 70] = 8'h3E;
    end

    // 写口：同步写
    always @(posedge wclk) begin
        if (we) mem[waddr] <= wdata;
    end

    // 读口：同步读，读出的数据比地址晚一拍
    always @(posedge rclk) begin
        rdata <= mem[raddr];
    end

endmodule

`timescale 1ns / 1ps
//=====================================================================
//  scancode2ascii : 扫描码 -> ASCII 查找表（讲义 6.2.2 "键盘扫描码"）
//
//  讲义："如果想迅速地将键盘扫描码转换为 ASCII 码，一个最简单的方法
//  就是利用查找表（LookUp Table, LUT）……转换表格请读者自行生成"，
//  并提示"转换可以考虑自行设计一个 ROM 并初始化"。
//
//  这里用 case 语句写这张表 —— 综合出来就是分布式 LUT ROM，
//  和用 IP 核生成一个 ROM 功能等价，但不需要 IP、仿真也简单。
//  表里的扫描码全部照讲义图 6-5（第二套扫描码）逐个核对过。
//
//  ------------------------------------------------------------------
//  两张表
//  ------------------------------------------------------------------
//    base    ：没按 Shift 时的 ASCII（字母出**小写**）
//    shifted ：按着 Shift 时的 ASCII（字母出大写，符号键盘出上档符号）
//
//  ASCII 表（十进制 / 十六进制）速查，对不上时先查这里：
//      'a' = 97 = 0x61      'A' = 65 = 0x41
//      '0' = 48 = 0x30      Space = 32 = 0x20
//      Enter(CR) = 13 = 0x0D    Tab = 9 = 0x09    Esc = 27 = 0x1B
//
//  讲义 6.4.1 只要求"字符和数字键"，所以功能键、F1~F12、小键盘这些
//  一律 valid = 0（上游据此决定要不要计入按键次数）。
//
//  valid = 0 的键按下去时，数码管的 ASCII 两位会显示 00。
// ======================================================================
module scancode2ascii (
    input  wire [7:0] scancode,
    input  wire       shift,      // 1 = Shift 正被按着
    output wire [7:0] ascii,      // 对应的 ASCII 码
    output wire       valid       // 0 = 这个键没有 ASCII（修饰键/功能键）
);

    //-----------------------------------------------------------------
    // 表一：不按 Shift
    //-----------------------------------------------------------------
    reg [7:0] base;
    reg       base_valid;

    always @(*) begin
        base_valid = 1'b1;
        case (scancode)
            8'h0D: base = 8'h09;    // Tab
            8'h0E: base = 8'h60;    // `
            8'h15: base = 8'h71;    // q
            8'h16: base = 8'h31;    // 1
            8'h1A: base = 8'h7A;    // z
            8'h1B: base = 8'h73;    // s
            8'h1C: base = 8'h61;    // a
            8'h1D: base = 8'h77;    // w
            8'h1E: base = 8'h32;    // 2
            8'h21: base = 8'h63;    // c
            8'h22: base = 8'h78;    // x
            8'h23: base = 8'h64;    // d
            8'h24: base = 8'h65;    // e
            8'h25: base = 8'h34;    // 4
            8'h26: base = 8'h33;    // 3
            8'h29: base = 8'h20;    // Space
            8'h2A: base = 8'h76;    // v
            8'h2B: base = 8'h66;    // f
            8'h2C: base = 8'h74;    // t
            8'h2D: base = 8'h72;    // r
            8'h2E: base = 8'h35;    // 5
            8'h31: base = 8'h6E;    // n
            8'h32: base = 8'h62;    // b
            8'h33: base = 8'h68;    // h
            8'h34: base = 8'h67;    // g
            8'h35: base = 8'h79;    // y
            8'h36: base = 8'h36;    // 6
            8'h3A: base = 8'h6D;    // m
            8'h3B: base = 8'h6A;    // j
            8'h3C: base = 8'h75;    // u
            8'h3D: base = 8'h37;    // 7
            8'h3E: base = 8'h38;    // 8
            8'h41: base = 8'h2C;    // ,
            8'h42: base = 8'h6B;    // k
            8'h43: base = 8'h69;    // i
            8'h44: base = 8'h6F;    // o
            8'h45: base = 8'h30;    // 0
            8'h46: base = 8'h39;    // 9
            8'h49: base = 8'h2E;    // .
            8'h4A: base = 8'h2F;    // /
            8'h4B: base = 8'h6C;    // l
            8'h4C: base = 8'h3B;    // ;
            8'h4D: base = 8'h70;    // p
            8'h4E: base = 8'h2D;    // -
            8'h52: base = 8'h27;    // '
            8'h54: base = 8'h5B;    // [
            8'h55: base = 8'h3D;    // =
            8'h5A: base = 8'h0D;    // Enter（回车 = CR）
            8'h5B: base = 8'h5D;    // ]
            8'h5D: base = 8'h5C;    // 反斜杠
            8'h66: base = 8'h08;    // Backspace
            8'h76: base = 8'h1B;    // Esc
            default: begin base = 8'h00; base_valid = 1'b0; end
        endcase
    end

    //-----------------------------------------------------------------
    // 表二：按着 Shift 时覆盖掉表一的结果
    //
    //   字母用一个判断统一处理（a~z 减 0x20 就是 A~Z），
    //   符号键和数字键的上档要一个个列。
    //-----------------------------------------------------------------
    reg [7:0] shifted;

    always @(*) begin
        if (base >= 8'h61 && base <= 8'h7A) shifted = base - 8'h20;  // a~z -> A~Z
        else                                shifted = base;

        case (scancode)
            8'h0E: shifted = 8'h7E;     // ` -> ~
            8'h16: shifted = 8'h21;     // 1 -> !
            8'h1E: shifted = 8'h40;     // 2 -> @
            8'h26: shifted = 8'h23;     // 3 -> #
            8'h25: shifted = 8'h24;     // 4 -> $
            8'h2E: shifted = 8'h25;     // 5 -> %
            8'h36: shifted = 8'h5E;     // 6 -> ^
            8'h3D: shifted = 8'h26;     // 7 -> &
            8'h3E: shifted = 8'h2A;     // 8 -> *
            8'h46: shifted = 8'h28;     // 9 -> (
            8'h45: shifted = 8'h29;     // 0 -> )
            8'h4E: shifted = 8'h5F;     // - -> _
            8'h55: shifted = 8'h2B;     // = -> +
            8'h54: shifted = 8'h7B;     // [ -> {
            8'h5B: shifted = 8'h7D;     // ] -> }
            8'h5D: shifted = 8'h7C;     // \ -> |
            8'h4C: shifted = 8'h3A;     // ; -> :
            8'h52: shifted = 8'h22;     // ' -> "
            8'h41: shifted = 8'h3C;     // , -> <
            8'h49: shifted = 8'h3E;     // . -> >
            8'h4A: shifted = 8'h3F;     // / -> ?
            default: ;                  // 其余（字母、空格、回车……）保持
        endcase
    end

    assign ascii = shift ? shifted : base;
    assign valid = base_valid;

endmodule

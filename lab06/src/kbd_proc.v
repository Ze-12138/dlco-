`timescale 1ns / 1ps
//=====================================================================
//  kbd_proc : 键盘处理状态机（讲义 6.4.1 "自行设计状态机"）
//
//  上游 ps2_keyboard 把扫描码一个个放进 FIFO，本模块负责：
//    * 按讲义 6.2.4 的握手时序把字节从 FIFO 里取出来
//    * 认出通码（按下）/ 断码（松开）/ 扩展前缀
//    * 得到"当前按键的键码"和"对应的 ASCII 码"
//    * 数按键总次数（按住不放只算一次）
//
//  ------------------------------------------------------------------
//  一、PS/2 的编码约定（讲义 6.2.1 / 图 6-5）
//  ------------------------------------------------------------------
//    通码 Make Code  ：按下某键时发的扫描码            例如 'A' = 1Ch
//    断码 Break Code ：松开时发 F0h + 该键的通码        例如 'A' = F0h 1Ch
//    扩展前缀 E0h    ：方向键/小键盘/右 Ctrl 之类的前缀，后跟通码或断码
//                      （右 Ctrl 松开 = E0h F0h 14h，共三帧）
//    不用扩展前缀的键按住不放会**反复发同一个通码**（连发 / typematic），
//    这就是"按住不放只算一次按键"要处理的情况。
//
//  ------------------------------------------------------------------
//  二、计数规则（讲义 6.4.1）
//  ------------------------------------------------------------------
//    讲义："七段数码管的最高两位显示按键的总次数。按住不放只算一次按键。"
//
//    * 只在"之前是松开状态"（key_down == 0）时才 +1
//      -> 连发的那一串通码自动被忽略
//    * 修饰键（Shift / Ctrl）**不计数**，也不占用键码/ASCII 显示
//      -> 按 Shift+A 时次数只 +1，显示的是 'A' 的键码和 ASCII
//
//  ------------------------------------------------------------------
//  三、和 ps2_keyboard 的握手
//  ------------------------------------------------------------------
//    讲义 6.2.4："需要在键盘控制器 ready 信号为 1 的情况下读取键盘数据，
//    确认读取完毕后将 nextdata_n 置零一个周期。这时，键盘控制器模块
//    收到确认读取完毕的信号，读指针前移，准备提供下一数据。"
//
//    所以是三个状态、每个字节走三拍：
//      S_IDLE : ready = 1 时把队首锁存进 code，同时拉低 nextdata_n
//      S_READ : 抬起 nextdata_n（上游在这一拍看到低电平，把读指针前移）
//      S_DEC  : 解码 code。<-- 必须在 S_READ 之后，
//               因为读指针是在 S_READ 那一拍结束时才更新的，
//               要等它更新完，data 才是下一个字节
//=====================================================================
module kbd_proc (
    input  wire       clk,
    input  wire       rst,          // 同步复位，高有效

    //---- 和 ps2_keyboard 的接口 ----
    input  wire [7:0] fifo_data,    // 队首扫描码
    input  wire       fifo_ready,   // 1 = FIFO 里有数据
    output reg        nextdata_n,   // 拉低一周期 = 确认取走

    //---- 给数码管和 LED 用 ----
    output reg  [7:0] cur_code,     // 当前按键的键码
    output reg  [7:0] cur_ascii,    // 对应的 ASCII 码
    output reg        ascii_valid,  // 该键有 ASCII（字符/数字键）
    output reg        key_down,     // 有键按着；0 = 松开了 -> 数码管低四位熄灭
    output reg  [7:0] press_cnt,    // 按键总次数
    output reg        shift_down,   // Shift 被按住（高级要求）
    output reg        ctrl_down     // Ctrl  被按住（高级要求）
);

    //-----------------------------------------------------------------
    // 状态编码
    //-----------------------------------------------------------------
    localparam [1:0] S_IDLE = 2'd0,     // 等 FIFO 有数据，取一个字节
                     S_READ = 2'd1,     // 抬起 nextdata_n
                     S_DEC  = 2'd2;     // 解码这个字节

    reg [1:0] state;
    reg [7:0] code;                     // 本次取出来的扫描码
    reg       ext;                      // 上一个字节是 E0 扩展前缀
    reg       brk;                      // 上一个字节是 F0 断码前缀

    //-----------------------------------------------------------------
    // 组合判断：这个扫描码是什么
    //-----------------------------------------------------------------
    wire is_shift = (code == 8'h12) || (code == 8'h59);   // 左 / 右 Shift
    wire is_ctrl  = (code == 8'h14);                      // 左 / 右 Ctrl
    wire is_mod   = is_shift | is_ctrl;

    // 扫描码 -> ASCII（用当前的 Shift 状态查表）
    wire [7:0] map_ascii;
    wire       map_valid;

    scancode2ascii u_map (
        .scancode (code),
        .shift    (shift_down),
        .ascii    (map_ascii),
        .valid    (map_valid)
    );

    //-----------------------------------------------------------------
    // 主状态机
    //-----------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            state       <= S_IDLE;
            nextdata_n  <= 1'b1;
            code        <= 8'h00;
            ext         <= 1'b0;
            brk         <= 1'b0;
            cur_code    <= 8'h00;
            cur_ascii   <= 8'h00;
            ascii_valid <= 1'b0;
            key_down    <= 1'b0;
            press_cnt   <= 8'd0;
            shift_down  <= 1'b0;
            ctrl_down   <= 1'b0;
        end
        else begin
            nextdata_n <= 1'b1;         // 默认不取数据，要用的时候拉低一拍

            case (state)
                //-----------------------------------------------------
                // 等数据：FIFO 有货就把队首锁存下来
                //-----------------------------------------------------
                S_IDLE: begin
                    if (fifo_ready) begin
                        code       <= fifo_data;
                        nextdata_n <= 1'b0;     // 拉低一拍，告诉上游"我取走了"
                        state      <= S_READ;
                    end
                end

                //-----------------------------------------------------
                // 抬起 nextdata_n，等上游把读指针移完
                //-----------------------------------------------------
                S_READ: begin
                    state <= S_DEC;
                end

                //-----------------------------------------------------
                // 解码这一帧
                //-----------------------------------------------------
                S_DEC: begin
                    if (code == 8'hE0) begin
                        // 扩展前缀：不显示、不计数，只记个标志
                        ext <= 1'b1;
                    end
                    else if (code == 8'hF0) begin
                        // 断码前缀：记标志。
                        // 这里**不能**清 ext —— E0 F0 14（右 Ctrl 松开）
                        // 需要带着 ext 一起走到第三帧才认得出来。
                        brk <= 1'b1;
                    end
                    else begin
                        //---- 1. 修饰键：只管组合键状态 ----
                        //    Shift 加 !ext 是因为 E0 12 是 PrintScreen 的前半段，
                        //    不是真的 Shift；Ctrl 不加是因为右 Ctrl 就是 E0 14。
                        if (is_shift & ~ext) shift_down <= ~brk;
                        if (is_ctrl)         ctrl_down  <= ~brk;

                        //---- 2. 字符/数字键：更新键码、ASCII、次数 ----
                        //    扩展键（方向键、小键盘…）按讲义要求直接忽略
                        if (~ext & ~is_mod) begin
                            if (brk) begin
                                // 松开 -> 数码管低四位熄灭
                                key_down <= 1'b0;
                            end
                            else begin
                                // 按下。之前是松开状态才算"新的一次按键"，
                                // 按住不放时键盘发的连发通码就落在这里被丢掉。
                                if (~key_down) press_cnt <= press_cnt + 8'd1;
                                cur_code <= code;
                                key_down <= 1'b1;
                            end
                            cur_ascii   <= map_ascii;
                            ascii_valid <= map_valid;
                        end

                        // 两个前缀标志用完就清，准备认下一帧
                        brk <= 1'b0;
                        ext <= 1'b0;
                    end

                    state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule

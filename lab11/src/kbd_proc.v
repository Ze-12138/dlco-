`timescale 1ns / 1ps
//=====================================================================
//  kbd_proc : lab11 PS/2 键盘命令解析
//
//  结构沿用 lab6 的按键处理状态机，区别只在输出：
//    * 每收到一个"字符键的通码"就产生一个单周期 char_valid 脉冲，
//      同时给出 char_ascii，供字符终端写入显存；
//    * 修饰键（Shift/Ctrl）只更新按下状态，不产生字符事件；
//    * 断开码（F0 前缀）不产生字符事件。
//
//  关于"按住某键时重复输出该字符"：
//    PS/2 键盘在按住某个键时会按 typematic 速率自动重发该键的通码
//    （make code）。本模块不对重发的通码做过滤，每个通码都产生一次
//    char_valid，因此按住键即连续输出，符合实验基本要求。
//
//  扩展前缀 E0 的处理与 lab6 相同：E0 只置扩展标志，其后的字节
//  （方向键、右 Ctrl 等）不参与字符输出。
//=====================================================================
module kbd_proc (
    input  wire       clk,          // 100MHz 系统时钟
    input  wire       rst,          // 同步复位，高有效

    //---- 与 ps2_keyboard 的接口 ----
    input  wire [7:0] fifo_data,    // 队首扫描码
    input  wire       fifo_ready,   // FIFO 非空
    output reg        nextdata_n,   // 低有效：确认取走一个字节

    //---- 字符事件 ----
    output reg  [7:0] char_ascii,   // 本次按键对应的 ASCII 码
    output reg        char_valid,   // 单周期脉冲：收到一个字符键通码
    output reg        shift_down,   // Shift 按下
    output reg        ctrl_down,    // Ctrl  按下
    output reg        key_down,     // 当前有字符键按下（调试用）

    //---- 方向键事件（扩展 E0 键）----
    output reg        move_up,      // 单周期脉冲
    output reg        move_down,
    output reg        move_left,
    output reg        move_right
);

    //-----------------------------------------------------------------
    // 状态机
    //-----------------------------------------------------------------
    localparam [1:0] S_IDLE = 2'd0,     // 等 FIFO 有数据
                     S_READ = 2'd1,     // 抬起 nextdata_n，让 FIFO 指针前移
                     S_DEC  = 2'd2;     // 解释刚取到的扫描码

    reg [1:0] state;
    reg [7:0] code;                     // 刚取出的扫描码
    reg       ext;                      // 上一个字节是 E0 扩展前缀
    reg       brk;                      // 上一个字节是 F0 断开前缀

    wire is_shift = (code == 8'h12) || (code == 8'h59);   // 左 / 右 Shift
    wire is_ctrl  = (code == 8'h14);                      // 左 / 右 Ctrl
    wire is_mod   = is_shift | is_ctrl;

    // 扫描码 -> ASCII（组合逻辑查表，见 scancode2ascii.v）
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
            char_ascii  <= 8'h00;
            char_valid  <= 1'b0;
            shift_down  <= 1'b0;
            ctrl_down   <= 1'b0;
            key_down    <= 1'b0;
            move_up     <= 1'b0;
            move_down   <= 1'b0;
            move_left   <= 1'b0;
            move_right  <= 1'b0;
        end
        else begin
            nextdata_n <= 1'b1;         // 默认不取数
            char_valid <= 1'b0;         // 默认无字符事件（保证单周期脉冲）
            move_up    <= 1'b0;
            move_down  <= 1'b0;
            move_left  <= 1'b0;
            move_right <= 1'b0;

            case (state)
                //-----------------------------------------------------
                // 等 FIFO：读出队首扫描码，同时发出取走确认
                //-----------------------------------------------------
                S_IDLE: begin
                    if (fifo_ready) begin
                        code       <= fifo_data;
                        nextdata_n <= 1'b0;
                        state      <= S_READ;
                    end
                end

                //-----------------------------------------------------
                // 抬高一拍 nextdata_n，让 FIFO 读指针前进
                //-----------------------------------------------------
                S_READ: begin
                    state <= S_DEC;
                end

                //-----------------------------------------------------
                // 解释一个字节
                //-----------------------------------------------------
                S_DEC: begin
                    if (code == 8'hE0) begin
                        // E0 扩展前缀：只置标志，等下一个字节
                        ext <= 1'b1;
                    end
                    else if (code == 8'hF0) begin
                        // F0 断开前缀：只置标志，注意不要清掉 ext
                        brk <= 1'b1;
                    end
                    else begin
                        //---- 1. 修饰键：只更新按下状态 ----
                        if (is_shift & ~ext) shift_down <= ~brk;
                        if (is_ctrl)         ctrl_down  <= ~brk;

                        //---- 2. 字符键：通码产生一次字符事件 ----
                        if (~ext & ~is_mod) begin
                            if (brk) begin
                                key_down <= 1'b0;
                            end
                            else begin
                                key_down <= 1'b1;
                                if (map_valid) begin
                                    char_ascii <= map_ascii;
                                    char_valid <= 1'b1;
                                end
                            end
                        end

                        //---- 3. 方向键：E0 + 75/72/6B/74 的通码 ----
                        if (ext & ~brk) begin
                            case (code)
                                8'h75: move_up    <= 1'b1;  // Up
                                8'h72: move_down  <= 1'b1;  // Down
                                8'h6B: move_left  <= 1'b1;  // Left
                                8'h74: move_right <= 1'b1;  // Right
                                default: ;
                            endcase
                        end

                        // 前缀标志无论通码/断码都只作用于紧邻的一个字节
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

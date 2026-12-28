`timescale 1ns / 1ps
//=====================================================================
//  term_ctrl : 字符终端控制器（光标 + 显存写口 + 全部扩展功能）
//
//  基本功能：
//    * 可打印字符 0x20~0x7E：写入当前光标位置，光标右移；
//    * 行末（第 69 列）再写字符：自动换到下一行行首；
//    * 回车 0x0D：光标移到下一行行首。
//
//  扩展功能：
//    * 行首命令提示符：可输入行（第 5 行起）行首显示 "> "，光标从
//      第 2 列开始；提示符是显存内容，上电初值和滚屏清行时写入；
//    * 自动滚屏：在最后一行回车或行满时，屏幕所有已输入行上移一行，
//      底部出现新的空白行（带提示符）；
//    * BackSpace 0x08：删除光标前一个字符，但不删除提示符；
//    * 删到本行输入起点后再按 BackSpace：光标回到上一行末尾的
//      非空字符之后；
//    * 方向键（move_up/down/left/right）：移动光标，不写显存，
//      左右移动不会进入提示符所在的第 0/1 列。
//
//  显存是 32 行 x 70 列的物理缓冲区，屏幕上只显示其中连续的 30 行。
//  top_phys 指向"逻辑第 0 行"对应的物理行；滚屏只需把 top_phys 加一，
//  再把新的底部物理行写成提示符 + 空格，不需要搬移 2000 多个字节。
//
//  line_end[row] 记录该逻辑行"最后一个非空格字符的位置 + 1"，用于
//  BackSpace 回退到上一行末尾。提示符 '>' 是非空格字符，所以可输入行
//  的 line_end 至少为 2。滚屏时这个数组也要跟着整体上移。
//=====================================================================
module term_ctrl #(
    parameter integer COLS   = 70,      // 每行字符数
    parameter integer ROWS   = 30,      // 屏幕字符行数
    parameter integer ADDR_W = 12       // 显存地址位宽
)(
    input  wire                   clk,
    input  wire                   rst,          // 同步复位，高有效

    //---- 来自 kbd_proc 的字符事件 ----
    input  wire [7:0]             char_ascii,
    input  wire                   char_valid,

    //---- 方向键事件（单周期脉冲）----
    input  wire                   move_up,
    input  wire                   move_down,
    input  wire                   move_left,
    input  wire                   move_right,

    //---- 字符显存写口 ----
    output reg                    we,
    output reg  [ADDR_W-1:0]      waddr,
    output reg  [7:0]             wdata,

    //---- 给显示流水线：逻辑光标位置与滚屏偏移 ----
    output wire [4:0]             cursor_row,
    output wire [6:0]             cursor_col,
    output wire [4:0]             top_row
);

    //-----------------------------------------------------------------
    // 光标与滚屏偏移
    //-----------------------------------------------------------------
    reg [4:0] cur_row;                  // 逻辑行 0 ~ 29
    reg [6:0] cur_col;                  // 列     0 ~ 69
    reg [4:0] top_phys;                 // 逻辑第 0 行对应的物理行

    assign cursor_row = cur_row;
    assign cursor_col = cur_col;
    assign top_row    = top_phys;

    // 逻辑行 -> 物理行（32 行循环，5bit 加法自动回绕）
    wire [4:0]        phys_row  = top_phys + cur_row;
    wire [ADDR_W-1:0] cur_addr  = phys_row * COLS + cur_col;

    // 滚屏后新的底部物理行 = 旧 top_phys + 30
    wire [4:0]        clear_row = top_phys + 5'd30;

    //-----------------------------------------------------------------
    // 行首提示符：第 5 行起，第 0/1 列是 "> "，可输入区从第 2 列开始
    //-----------------------------------------------------------------
    wire [6:0] line_start = (cur_row >= 5'd5) ? 7'd2 : 7'd0;
    wire [6:0] next_start = (cur_row + 5'd1 >= 5'd5) ? 7'd2 : 7'd0;
    wire [6:0] prev_start = (cur_row >= 5'd6) ? 7'd2 : 7'd0;

    //-----------------------------------------------------------------
    // 每个逻辑行最后一个非空格字符的位置 + 1
    //-----------------------------------------------------------------
    reg [6:0] line_end [0:ROWS-1];

    //-----------------------------------------------------------------
    // 滚屏清行状态机
    //-----------------------------------------------------------------
    localparam S_IDLE  = 1'b0,
               S_CLEAR = 1'b1;

    reg        state;
    reg [4:0]  clear_phys;
    reg [6:0]  clear_col;
    reg        scroll_req;              // 组合请求，在时钟块内用阻塞赋值

    integer i;

    //-----------------------------------------------------------------
    // 上电初值：光标从第 5 行提示符之后开始
    //-----------------------------------------------------------------
    initial begin
        cur_row   = 5'd5;
        cur_col   = 7'd2;
        top_phys  = 5'd0;
        we        = 1'b0;
        waddr     = {ADDR_W{1'b0}};
        wdata     = 8'h00;
        state     = S_IDLE;
        clear_phys = 5'd0;
        clear_col = 7'd0;
        scroll_req = 1'b0;
        for (i = 0; i < ROWS; i = i + 1)
            line_end[i] = 7'd0;
        // 欢迎信息三行的末尾位置（最后一个非空格字符 + 1）
        line_end[0] = 7'd41;
        line_end[1] = 7'd36;
        line_end[3] = 7'd50;
        // 第 5 行只有提示符 "> "，非空末尾为 2
        line_end[5] = 7'd2;
    end

    //-----------------------------------------------------------------
    // 主逻辑
    //-----------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            cur_row    <= 5'd5;
            cur_col    <= 7'd2;
            top_phys   <= 5'd0;
            we         <= 1'b0;
            waddr      <= {ADDR_W{1'b0}};
            wdata      <= 8'h00;
            state      <= S_IDLE;
            clear_phys <= 5'd0;
            clear_col  <= 7'd0;
            scroll_req  = 1'b0;

            for (i = 0; i < ROWS; i = i + 1)
                line_end[i] <= 7'd0;
            line_end[0] <= 7'd41;
            line_end[1] <= 7'd36;
            line_end[3] <= 7'd50;
            line_end[5] <= 7'd2;
        end
        else begin
            we         <= 1'b0;         // 默认不写
            scroll_req  = 1'b0;         // 默认不滚屏

            case (state)
                //-----------------------------------------------------
                // 正常处理键盘事件
                //-----------------------------------------------------
                S_IDLE: begin
                    if (char_valid) begin
                        case (char_ascii)
                            //---- 回车 ----
                            8'h0D: begin
                                if (cur_row < ROWS-1) begin
                                    cur_row <= cur_row + 5'd1;
                                    cur_col <= next_start;
                                end
                                else
                                    scroll_req = 1'b1;
                            end

                            //---- 退格 ----
                            8'h08: begin
                                if (cur_col > line_start) begin
                                    // 删除光标前一个字符（不会删提示符）
                                    cur_col <= cur_col - 7'd1;
                                    we      <= 1'b1;
                                    waddr   <= phys_row * COLS + (cur_col - 7'd1);
                                    wdata   <= 8'h20;
                                    if (line_end[cur_row] == cur_col)
                                        line_end[cur_row] <= cur_col - 7'd1;
                                end
                                else if (cur_row > 0) begin
                                    // 输入起点退格：回到上一行末尾非空字符后
                                    // 上一行写满 70 列时钳位到第 69 列
                                    cur_row <= cur_row - 5'd1;
                                    cur_col <= (line_end[cur_row-5'd1] >= COLS)
                                               ? (COLS-1)
                                               : ((line_end[cur_row-5'd1] > prev_start)
                                                  ? line_end[cur_row-5'd1] : prev_start);
                                end
                            end

                            //---- 可打印字符 ----
                            default: begin
                                if (char_ascii >= 8'h20 && char_ascii <= 8'h7E) begin
                                    we    <= 1'b1;
                                    waddr <= cur_addr;
                                    wdata <= char_ascii;

                                    // 更新该行"非空末尾"
                                    if (char_ascii != 8'h20 &&
                                        (cur_col + 7'd1 > line_end[cur_row]))
                                        line_end[cur_row] <= cur_col + 7'd1;

                                    // 行满自动换行
                                    if (cur_col == COLS-1) begin
                                        if (cur_row < ROWS-1) begin
                                            cur_row <= cur_row + 5'd1;
                                            cur_col <= next_start;
                                        end
                                        else
                                            scroll_req = 1'b1;
                                    end
                                    else begin
                                        cur_col <= cur_col + 7'd1;
                                    end
                                end
                            end
                        endcase
                    end

                    //---- 方向键：只移动光标，不进入提示符列 ----
                    if (move_left  && cur_col > line_start)
                        cur_col <= cur_col - 7'd1;
                    if (move_right && cur_col < COLS-1)
                        cur_col <= cur_col + 7'd1;
                    if (move_up    && cur_row > 0) begin
                        cur_row <= cur_row - 5'd1;
                        if ((cur_row - 5'd1 >= 5'd5) && (cur_col < 7'd2))
                            cur_col <= 7'd2;
                    end
                    if (move_down  && cur_row < ROWS-1) begin
                        cur_row <= cur_row + 5'd1;
                        if ((cur_row + 5'd1 >= 5'd5) && (cur_col < 7'd2))
                            cur_col <= 7'd2;
                    end

                    //---- 滚屏：偏移加一，清空新的底部行并写提示符 ----
                    if (scroll_req) begin
                        top_phys   <= top_phys + 5'd1;
                        cur_row    <= ROWS-1;
                        cur_col    <= 7'd2;
                        state      <= S_CLEAR;
                        clear_phys <= clear_row;
                        clear_col  <= 7'd0;

                        // line_end 数组整体上移，新底行只有提示符
                        for (i = 0; i < ROWS-1; i = i + 1)
                            line_end[i] <= line_end[i+1];
                        line_end[ROWS-1] <= 7'd2;
                    end
                end

                //-----------------------------------------------------
                // 清空新的底部物理行：第 0 列写 '>'，其余写空格
                //-----------------------------------------------------
                S_CLEAR: begin
                    we    <= 1'b1;
                    waddr <= clear_phys * COLS + clear_col;
                    wdata <= (clear_col == 7'd0) ? 8'h3E : 8'h20;

                    if (clear_col == COLS-1)
                        state <= S_IDLE;
                    else
                        clear_col <= clear_col + 7'd1;
                end
            endcase
        end
    end

endmodule

`timescale 1ns / 1ps
//=====================================================================

//=====================================================================
module lab9_top #(
    parameter integer HALF_RUN  = 500,      // 自由运行半周期（100MHz 周期数）
    parameter integer HALF_STEP = 50_000,   // 单步半周期（1 ms）
    parameter integer DEBOUNCE  = 100_000,  // 按键消抖 1 ms
    parameter         PROGRAM   = "sw/demo.hex"
)(
    input  wire        clk_100m,    // E3   100 MHz
    input  wire        cpu_resetn,  // C12  红色复位按钮，低有效
    input  wire        btnc,        // N17  单步按钮
    input  wire [15:0] SW,          // 16 位拨码开关
    output wire [15:0] LED,         // 16 位 LED
    output wire [7:0]  An,          // 数码管位选，低有效
    output wire [7:0]  F            // 数码管段选，低有效
);

    wire cpu_rst = ~cpu_resetn;

    //=================================================================
    //  一、开关分配
    //=================================================================
    wire [1:0] mode      = SW[9:8];
    wire       step_mode = SW[10];

    //=================================================================
    //  二、BTNC 消抖，产生单次脉冲 btn_press
    //=================================================================
    //  两级同步 + 1ms 稳定计数：只有电平稳定 DEBOUNCE 个 100MHz 周期
    //  才认账，机械抖动不会产生多个脉冲。
    reg [1:0]  btn_sync;
    reg        btn_level;      // 消抖后的电平
    reg        btn_level_d;    // 打一拍，用来取上升沿
    reg [16:0] db_cnt;

    always @(posedge clk_100m or posedge cpu_rst) begin
        if (cpu_rst) begin
            btn_sync    <= 2'b00;
            btn_level   <= 1'b0;
            btn_level_d <= 1'b0;
            db_cnt      <= 17'd0;
        end
        else begin
            btn_sync <= {btn_sync[0], btnc};

            if (btn_sync[1] == btn_level) begin
                db_cnt <= 17'd0;               // 电平没变，重新计数
            end
            else if (db_cnt == DEBOUNCE - 1) begin
                btn_level <= btn_sync[1];      // 稳定 1ms，接受新电平
                db_cnt    <= 17'd0;
            end
            else begin
                db_cnt <= db_cnt + 1'b1;
            end

            btn_level_d <= btn_level;
        end
    end

    // 消抖后电平的上升沿 = 按了一下
    wire btn_press = btn_level & ~btn_level_d;

    //=================================================================
    //  三、CPU 时钟生成
    //=================================================================
    (* keep = "true" *) reg cpu_clk_reg;   // 分频/单步产生的 CPU 时钟
    wire       cpu_clk;                    // 经过 BUFG 的版本
    reg [1:0]  step_state;     // 0 空闲, 1 低电平半周期, 2 高电平半周期
    reg [31:0] half_cnt;

    always @(posedge clk_100m or posedge cpu_rst) begin
        if (cpu_rst) begin
            cpu_clk_reg <= 1'b1;        // 复位时停在空闲高电平
            step_state <= 2'd0;
            half_cnt   <= 32'd0;
        end
        else if (step_mode) begin
            // ---- 单步模式 ----
            case (step_state)
                2'd0: begin
                    cpu_clk_reg <= 1'b1;
                    half_cnt <= 32'd0;
                    if (btn_press) begin
                        cpu_clk_reg <= 1'b0;   // 产生下降沿（周期中点：dmem 读）
                        step_state <= 2'd1;
                    end
                end
                2'd1: begin
                    if (half_cnt == HALF_STEP - 1) begin
                        cpu_clk_reg <= 1'b1;   // 产生上升沿（写回 / PC 更新）
                        half_cnt   <= 32'd0;
                        step_state <= 2'd2;
                    end
                    else begin
                        half_cnt <= half_cnt + 1'b1;
                    end
                end
                2'd2: begin
                    step_state <= 2'd0;       // 高电平保持，等下一次按键
                end
                default: step_state <= 2'd0;
            endcase
        end
        else begin
            // ---- 自由运行模式 ----
            step_state <= 2'd0;
            if (half_cnt == HALF_RUN - 1) begin
                cpu_clk_reg <= ~cpu_clk_reg;
                half_cnt <= 32'd0;
            end
            else begin
                half_cnt <= half_cnt + 1'b1;
            end
        end
    end

    // CPU 时钟过 BUFG，走全局时钟网络；同时让约束文件能用固定引脚名
    // u_cpuclk_bufg/O 建 generated clock。
    BUFG u_cpuclk_bufg (
        .I(cpu_clk_reg),
        .O(cpu_clk)
    );

    //=================================================================
    //  四、CPU
    //=================================================================
    wire [31:0] imemaddr;
    wire [31:0] instr;
    wire        imemclk;

    wire [31:0] dmemaddr;
    wire [31:0] dmemdataout;
    wire [31:0] dmemdatain;
    wire        dmemrdclk;
    wire        dmemwrclk;
    wire [2:0]  dmemop;
    wire        dmemwe;
    wire [31:0] dbgdata;      // = PC

    rv32is u_cpu (
        .clock      (cpu_clk),
        .reset      (cpu_rst),
        .imemaddr   (imemaddr),
        .imemdataout(instr),
        .imemclk    (imemclk),
        .dmemaddr   (dmemaddr),
        .dmemdataout(dmemdataout),
        .dmemdatain (dmemdatain),
        .dmemrdclk  (dmemrdclk),
        .dmemwrclk  (dmemwrclk),
        .dmemop     (dmemop),
        .dmemwe     (dmemwe),
        .dbgdata    (dbgdata)
    );

    //=================================================================
    //  五、指令存储器（256 KiB，程序来自 PROGRAM 参数）
    //=================================================================
    imem256 #(
        .INIT_FILE(PROGRAM)
    ) u_imem (
        .clock  (imemclk),
        .we     (1'b0),                 // 指令存储器只读
        .waddr  (imemaddr[17:2]),
        .wdata  (32'd0),
        .address(imemaddr[17:2]),
        .q      (instr)
    );

    //=================================================================
    //  六、数据存储器 + MMIO
    //=================================================================
    // 地址高 4 位为 0xF 的访问走 MMIO，其余走 dmem128
    wire mmio = (dmemaddr[31:28] == 4'hF);

    wire [31:0] mmio_rdata = (dmemaddr == 32'hF000_0000)
                             ? {16'b0, SW}
                             : 32'd0;

    wire [31:0] mem_rdata;

    // CPU 的 dmemdataout 输入：MMIO 或真实存储器二选一
    assign dmemdataout = mmio ? mmio_rdata : mem_rdata;

    // MMIO 写不落到 dmem128
    wire mem_we = dmemwe & ~mmio;

    dmem128 u_dmem (
        .addr   (dmemaddr),
        .dataout(mem_rdata),
        .datain (dmemdatain),
        .rdclk  (dmemrdclk),
        .wrclk  (dmemwrclk),
        .memop  (dmemop),
        .we     (mem_we)
    );

    //=================================================================
    //  七、结果寄存器和 done 标志
    //=================================================================
    reg [31:0] result;
    reg        done;

    always @(posedge cpu_clk or posedge cpu_rst) begin
        if (cpu_rst) begin
            result <= 32'd0;
            done   <= 1'b0;
        end
        else begin
            if (dmemwe && (dmemaddr == 32'hF000_0004))
                result <= dmemdatain;
            if (dmemwe && (dmemaddr == 32'hF000_0008))
                done   <= 1'b1;
        end
    end

    //=================================================================
    //  八、显示
    //=================================================================
    // 8 位数码管显示 32 位结果；done 后点亮 An[3] 的小数点
    wire [7:0] dp = done ? 8'b0000_1000 : 8'b0000_0000;

    disp_mux #(
        .SCAN_DIV(100_000)       // 100MHz 下每位 1ms
    ) u_disp (
        .clk  (clk_100m),
        .rst  (cpu_rst),
        .disp (result),
        .blank(8'h00),
        .dp   (dp),
        .An   (An),
        .F    (F)
    );

    // LED 显示 PC 低 16 位
    assign LED = dbgdata[15:0];

endmodule

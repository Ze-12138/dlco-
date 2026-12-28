`timescale 1ns / 1ps
//=====================================================================
//  tb_timer : timer_top 自检 testbench
//  把 CLK_FREQ 参数改小, 让"1 秒" = 4 个时钟, 仿真才跑得动
//  架构: 分频器输出真正的 1Hz 方波, 计数器直接用 clk_1hz 当时钟
//=====================================================================
module tb_timer;

    localparam integer CLK_FREQ = 4;          // 1 "秒" = 4 clk = 40ns
    localparam integer SEC_NS   = CLK_FREQ * 10;

    reg  clk         = 1'b0;
    reg  rst         = 1'b0;
    reg  start_pause = 1'b0;
    wire [7:0] AN;
    wire [6:0] seg;
    wire led_tip;

    timer_top #(.CLK_FREQ(CLK_FREQ)) dut (
        .clk_100m    (clk),
        .rst         (rst),
        .start_pause (start_pause),
        .AN          (AN),
        .seg         (seg),
        .led_tip     (led_tip)
    );

    always #5 clk = ~clk;                     // 100MHz

    wire [3:0] ones = dut.ones;               // 探针: 个位
    wire [3:0] tens = dut.tens;               // 探针: 十位

    function [6:0] seg2bits;                  // BCD -> 期望段码
        input [3:0] b;
        begin
            case (b)
                4'd0: seg2bits = 7'b1000000;
                4'd1: seg2bits = 7'b1111001;
                4'd2: seg2bits = 7'b0100100;
                4'd3: seg2bits = 7'b0110000;
                4'd4: seg2bits = 7'b0011001;
                4'd5: seg2bits = 7'b0010010;
                4'd6: seg2bits = 7'b0000010;
                4'd7: seg2bits = 7'b1111000;
                4'd8: seg2bits = 7'b0000000;
                4'd9: seg2bits = 7'b0010000;
                default: seg2bits = 7'b1111111;
            endcase
        end
    endfunction

    integer errors = 0;
    integer i;
    integer exp;
    reg [7:0] an_prev;                        // 用于观察位选相位的变化

    // 等一个 1Hz 上升沿, 并停在"计数器已更新"的时刻
    // 计数器就是在 clk_1hz 的上升沿翻转的, 所以沿后 #1 采到的就是新值
    task wait_tick;
        begin
            @(posedge dut.clk_1hz);
            #1;
        end
    endtask

    // 开始/暂停直接在 clk 的下降沿赋值: 1Hz 沿只可能发生在 clk 的上升沿,
    // 下降沿离任何 1Hz 沿都差半个 100MHz 周期, 天然不会撞上竞争。
    task start_run;
        begin
            @(negedge clk);
            start_pause = 1'b1;
        end
    endtask

    task stop_run;
        begin
            @(negedge clk);
            start_pause = 1'b0;
        end
    endtask

    initial begin
        $display("===== timer_top 自检开始 (1 秒 = %0d ns) =====", SEC_NS);

        //--------------------------------------------------
        // 1. 上电清零
        //--------------------------------------------------
        rst = 1'b1;
        #(SEC_NS * 3);
        rst = 1'b0;
        #(SEC_NS);
        if (ones !== 4'd0 || tens !== 4'd0) begin
            $display("  FAIL [上电清零] 实际 %0d%0d", tens, ones);
            errors = errors + 1;
        end else
            $display("1) 上电清零                OK");

        //--------------------------------------------------
        // 2. 暂停状态不该计数
        //--------------------------------------------------
        #(SEC_NS * 10);
        if (ones !== 4'd0 || tens !== 4'd0) begin
            $display("  FAIL [暂停不计数] 实际 %0d%0d", tens, ones);
            errors = errors + 1;
        end else
            $display("2) 暂停时不计数             OK");

        //--------------------------------------------------
        // 3. 开始计数, 跑 2 轮完整 00~59, 逐秒比对
        //    (这是"不往前走"的正面对照)
        //--------------------------------------------------
        start_run;
        for (i = 0; i < 120; i = i + 1) begin
            wait_tick;
            exp = (i + 1) % 60;
            if (ones !== (exp % 10) || tens !== (exp / 10)) begin
                $display("  FAIL [计数] t=%0t 期望 %0d%0d, 实际 %0d%0d",
                         $time, exp/10, exp%10, tens, ones);
                errors = errors + 1;
            end
            if (exp == 0) begin               // 59 -> 00 这一刻 LED 应该亮
                if (led_tip !== 1'b1) begin
                    $display("  FAIL [LED] t=%0t 59->00 时 led_tip 没拉高", $time);
                    errors = errors + 1;
                end
            end
            else if (led_tip !== 1'b0) begin
                $display("  FAIL [LED] t=%0t 非 59 时 led_tip 不该亮", $time);
                errors = errors + 1;
            end
            if (errors > 8) begin
                $display("  错误太多, 提前结束");
                $finish;
            end
        end
        if (errors == 0) $display("3) 00~59 循环两轮 + LED     OK");

        //--------------------------------------------------
        // 4. 暂停后数值保持
        //--------------------------------------------------
        stop_run;
        exp = tens * 10 + ones;
        #(SEC_NS * 12);
        if ((tens * 10 + ones) !== exp) begin
            $display("  FAIL [暂停保持] 期望 %0d, 实际 %0d", exp, tens*10 + ones);
            errors = errors + 1;
        end else
            $display("4) 暂停后数值保持(%0d)      OK", exp);

        //--------------------------------------------------
        // 5. 暂停状态下清零 —— 原代码这里就是坏的
        //--------------------------------------------------
        rst = 1'b1;
        #(SEC_NS * 2);
        if (ones !== 4'd0 || tens !== 4'd0) begin
            $display("  FAIL [暂停清零] 期望 00, 实际 %0d%0d", tens, ones);
            errors = errors + 1;
        end else
            $display("5) 暂停状态下清零           OK");
        rst = 1'b0;
        #(SEC_NS * 2);
        if (ones !== 4'd0 || tens !== 4'd0) begin
            $display("  FAIL [松清零] 期望 00, 实际 %0d%0d", tens, ones);
            errors = errors + 1;
        end else
            $display("6) 松开清零后保持 00        OK");

        //--------------------------------------------------
        // 6. 显示译码 + 位选: 停在 07, 分别抓两个扫描相位的段码
        //    扫描相位 500us, 要等到。
        //    注意: 复位释放后扫描停在个位相位不动, 必须等一次真正的相位
        //    切换再检查, 否则抓到的是复位时留下的旧段码; 而且段码寄存器比
        //    计数器晚一拍, 等一次切换也就自然跟上了。
        //--------------------------------------------------
        start_run;
        repeat (7) wait_tick;
        stop_run;
        if (ones !== 4'd7 || tens !== 4'd0) begin
            $display("  FAIL [译码前置] 期望 07, 实际 %0d%0d", tens, ones);
            errors = errors + 1;
        end

        // 等扫描真正换位(复位后它停在个位相位不动)
        an_prev = AN;
        while (AN === an_prev) @(negedge clk);

        // 个位相位: AN[0] 拉低
        while (AN !== 8'b1111_1110) @(negedge clk);
        if (seg !== seg2bits(ones)) begin
            $display("  FAIL [个位段码] 期望 %b, 实际 %b", seg2bits(ones), seg);
            errors = errors + 1;
        end

        // 十位相位: AN[1] 拉低
        while (AN !== 8'b1111_1101) @(negedge clk);
        if (seg !== seg2bits(tens)) begin
            $display("  FAIL [十位段码] 期望 %b, 实际 %b", seg2bits(tens), seg);
            errors = errors + 1;
        end

        // 任何时刻都只允许一位被选中
        for (i = 0; i < 200; i = i + 1) begin
            @(negedge clk);
            if (AN !== 8'b1111_1110 && AN !== 8'b1111_1101) begin
                $display("  FAIL [位选] AN=%b, 只应有一位拉低", AN);
                errors = errors + 1;
                i = 200;
            end
        end
        $display("7) 数码管位选 + 七段译码    OK");

        //--------------------------------------------------
        $display("");
        if (errors == 0) $display("===== 全部测试通过 =====");
        else             $display("===== 有 %0d 项失败 =====", errors);
        $finish;
    end

    // 仿真超时保护 (扫描相位最坏要等 ~1ms)
    initial begin
        #5_000_000;
        $display("===== 仿真超时 =====");
        $finish;
    end

endmodule

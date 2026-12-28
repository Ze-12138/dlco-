`timescale 1ns / 1ps

module lab8_top #(
    parameter integer SCAN_DIV = 100_000        // 数码管每位 1ms
)(
    input  wire        clk_100m,    // E3   100MHz
    input  wire        cpu_resetn,  // C12  红色复位按钮，低有效
    input  wire [15:0] SW,          // 拨码开关
    output wire [15:0] LED,         // 状态指示
    output wire [7:0]  An,          // 数码管位选，低有效
    output wire [7:0]  F            // 数码管段选，低有效
);

    wire rst = ~cpu_resetn;

    // 一、开关分配
   
    wire [2:0]  memop = SW[2:0];        // 存储器操作类型
    wire        we    = SW[3];          // 写使能
    wire [3:0]  addr  = SW[7:4];        // 地址低 4 位
    wire [7:0]  wbyte = SW[15:8];       // 8 位写数据

    
    wire [31:0] wdata = {wbyte, wbyte, wbyte, wbyte};

    // 字节地址：开关只给低 4 位，其余高位补 0
    wire [16:0] byte_addr = {13'd0, addr};

  
    // 二、数据存储器
    
    wire [31:0] rdata;

    dmem u_dmem (
        .clk  (clk_100m),
        .we   (we),
        .memop(memop),
        .addr (byte_addr),
        .wdata(wdata),
        .rdata(rdata)
    );

   
    // 三、数码管：32 位结果按十六进制显示
    
    wire [31:0] disp  = rdata;
    wire [7:0]  blank = 8'h00;          // 8 位全显示
    wire [7:0]  dp    = 8'b0000_1000;   // An[3] 点小数点，把高 16 位和低 16 位分开

    disp_mux #(
        .SCAN_DIV(SCAN_DIV)
    ) u_disp (
        .clk  (clk_100m),
        .rst  (rst),
        .disp (disp),
        .blank(blank),
        .dp   (dp),
        .An   (An),
        .F    (F)
    );

    
    // 四、LED：低 16 位结果
   
    assign LED = rdata[15:0];

endmodule

`timescale 1ns / 1ps

module dmem (
    input  wire        clk,
    input  wire        we,          // 写使能，高有效
    input  wire [2:0]  memop,       // 存储器操作类型
    input  wire [16:0] addr,        // 字节地址（128 KiB -> 17 位）
    input  wire [31:0] wdata,       // 写数据
    output reg  [31:0] rdata        // 读数据（已按 MemOP 扩展）
);

    localparam integer WORDS = 32768;   // 128 KiB / 4

    (* ram_style = "block" *) reg [31:0] ram [0:WORDS-1];

  
    integer i;
    initial begin
        for (i = 0; i < WORDS; i = i + 1)
            ram[i] = 32'd0;
    end

  
    // 一、写：按 MemOP 和地址低位生成 4 个字节使能
   
    wire [3:0] be;
    assign be = (memop == 3'b010) ? 4'b1111 :                    // sw
                (memop == 3'b001) ? (addr[1] ? 4'b1100 : 4'b0011) : // sh
                (addr[1:0] == 2'd0) ? 4'b0001 :                  // sb，byte0
                (addr[1:0] == 2'd1) ? 4'b0010 :                  // sb，byte1
                (addr[1:0] == 2'd2) ? 4'b0100 :                  // sb，byte2
                                      4'b1000;                   // sb，byte3

    always @(posedge clk) begin
        if (we) begin
            if (be[0]) ram[addr[16:2]][7:0]   <= wdata[7:0];
            if (be[1]) ram[addr[16:2]][15:8]  <= wdata[15:8];
            if (be[2]) ram[addr[16:2]][23:16] <= wdata[23:16];
            if (be[3]) ram[addr[16:2]][31:24] <= wdata[31:24];
        end
    end

    reg [31:0] word_r;
    reg [2:0]  memop_r;
    reg [1:0]  addr_low_r;

    always @(posedge clk) begin
        word_r     <= ram[addr[16:2]];
        memop_r    <= memop;
        addr_low_r <= addr[1:0];
    end

    // 按地址低 2 位从整字里挑出字节 / 半字
    wire [7:0]  byte_sel = word_r[{addr_low_r, 3'b000} +: 8];
    wire [15:0] half_sel = addr_low_r[1] ? word_r[31:16] : word_r[15:0];

    always @(*) begin
        case (memop_r)
            3'b000: rdata = {{24{byte_sel[7]}},  byte_sel};    // lb  符号扩展
            3'b001: rdata = {{16{half_sel[15]}}, half_sel};    // lh  符号扩展
            3'b100: rdata = {24'b0, byte_sel};                 // lbu 零扩展
            3'b101: rdata = {16'b0, half_sel};                 // lhu 零扩展
            default: rdata = word_r;                           // lw（写操作时也给整字）
        endcase
    end

endmodule

`timescale 1ns / 1ps
//=====================================================================
//  alu32 : RV32I 算术逻辑单元（讲义 8.2 / 表 8-2）
//
//  ALUctr[2:0] 选运算，ALUctr[3] 当"补充控制位"：
//
//    ALUctr[3]  ALUctr[2:0]   运算
//    ---------  -----------   -------------------------------------
//        0         000        加法        A + B
//        1         000        减法        A - B
//        x         001        左移        A << B[4:0]
//        0         010        slt         A - B，输出 Less（带符号比较）
//        1         010        sltu        A - B，输出 Less（无符号比较）
//        x         011        直通 B      ALUOut = B
//        x         100        异或        A ^ B
//        0         101        逻辑右移    A >> B[4:0]
//        1         101        算术右移    A >>> B[4:0]
//        x         110        或          A | B
//        x         111        与          A & B
//
//  加减法共用一个加法器：减法 = A + ~B + 1。
//  Less 也从这个加法器的结果导出：
//    无符号：减法有借位（carry_out == 0）就是 A < B
//    带符号：符号不同时看 A 的符号位；符号相同时看差的符号位
//  Zero / Carry / Overflow 分别是"结果为零 / 进位 / 有符号溢出"。
//=====================================================================
module alu32 (
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [3:0]  aluctr,
    output reg  [31:0] aluout,
    output wire        zero,
    output wire        less,
    output wire        carry,
    output wire        overflow
);

    wire [2:0] op = aluctr[2:0];

    // 000 且 ALUctr[3]=1 -> 减法；010 无论 ALUctr[3] 都是减法（比较）
    wire is_sub = ((op == 3'b000) && aluctr[3]) || (op == 3'b010);

    wire [31:0] b_op  = is_sub ? ~b : b;
    wire [32:0] sum33 = {1'b0, a} + {1'b0, b_op} + is_sub;
    wire [31:0] sum   = sum33[31:0];
    wire        cout  = sum33[32];

    // ---- 比较结果 ----
    wire less_signed   = (a[31] != b[31]) ? a[31] : sum[31];
    wire less_unsigned = ~cout;
    wire less_sel      = aluctr[3] ? less_unsigned : less_signed;

    // ---- 移位 ----
    // 算术右移要先把 A 声明成有符号再移。
    // 如果直接写在 ?: 里面（cond ? ($signed(a) >>> n) : (a >> n)），
    // 条件运算符会把两个分支统一成无符号，仿真里会退化成逻辑右移。
    wire signed [31:0] a_signed = a;
    wire [31:0] shl_res = a << b[4:0];
    wire [31:0] shr_res = a >> b[4:0];
    wire [31:0] sar_res = a_signed >>> b[4:0];

    // ---- 运算结果 ----
    always @(*) begin
        case (op)
            3'b000:  aluout = sum;                          // 加 / 减
            3'b001:  aluout = shl_res;                      // 左移
            3'b010:  aluout = {31'b0, less_sel};            // slt / sltu
            3'b011:  aluout = b;                            // 直通 B
            3'b100:  aluout = a ^ b;                        // 异或
            3'b101:  aluout = aluctr[3] ? sar_res : shr_res; // 算术 / 逻辑右移
            3'b110:  aluout = a | b;                        // 或
            3'b111:  aluout = a & b;                        // 与
            default: aluout = 32'd0;
        endcase
    end

    assign zero     = (aluout == 32'd0);
    assign less     = less_sel;
    assign carry    = cout;
    assign overflow = (a[31] == b_op[31]) && (sum[31] != a[31]);

endmodule

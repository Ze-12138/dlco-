`timescale 1ns / 1ps
//=====================================================================

module rv32is (
    input  wire        clock,        // CPU 时钟
    input  wire        reset,        // 高有效复位

    // 指令存储器接口
    output wire [31:0] imemaddr,     // 指令地址（字节地址）
    input  wire [31:0] imemdataout,  // 读出的指令
    output wire        imemclk,      // 指令存储器时钟

    // 数据存储器接口
    output wire [31:0] dmemaddr,     // 数据地址（字节地址）
    input  wire [31:0] dmemdataout,  // 读出的数据
    output wire [31:0] dmemdatain,   // 要写入的数据（= rs2，不预移位）
    output wire        dmemrdclk,    // 数据存储器读时钟
    output wire        dmemwrclk,    // 数据存储器写时钟
    output wire [2:0]  dmemop,       // 访存类型（MemOP）
    output wire        dmemwe,       // 写使能

    // 调试输出：testbench 用它检查 PC
    output wire [31:0] dbgdata
);

    //=================================================================
    //  一、取指：PC / NextPC / 指令存储器
    //=================================================================
    wire [31:0] pc;
    wire [31:0] nextpc_raw;

  
    reg rst_hist;
    reg fetched;

    initial begin
        rst_hist = 1'b0;
        fetched  = 1'b0;
    end

    // 纯采样，不带复位：记录上一个时钟沿时 reset 的值
    always @(posedge clock) begin
        rst_hist <= reset;
    end

    // 任何非 reset 的上升沿都算"已经取过指"
    always @(posedge clock or posedge reset) begin
        if (reset) fetched <= 1'b0;
        else       fetched <= 1'b1;
    end

    wire do_fetch = reset | (~rst_hist & ~fetched);

    // 复位中或需要补取指 -> 下一地址强制 0，且本周期不写回
    wire [31:0] nextpc = do_fetch ? 32'd0 : nextpc_raw;

    // PC 寄存器：上升沿装 NextPC。
    // 用异步复位是为了上板按复位键时 PC 立刻回 0（单步模式下时钟可能停着）。
    reg [31:0] pc_reg;
    always @(posedge clock or posedge reset) begin
        if (reset) pc_reg <= 32'd0;
        else       pc_reg <= nextpc;
    end
    assign pc = pc_reg;

    // 指令存储器地址用 NextPC，原因见文件头。
    // testmem 是上升沿读，所以 imemclk 直接接 clock。
    assign imemaddr = nextpc;
    assign imemclk  = clock;

    //=================================================================
    //  二、指令译码字段
    //=================================================================
    wire [31:0] instr = imemdataout;
    wire [6:0]  opcode = instr[6:0];
    wire [4:0]  rs1    = instr[19:15];
    wire [4:0]  rs2    = instr[24:20];
    wire [4:0]  rd     = instr[11:7];
    wire [2:0]  func3  = instr[14:12];
    wire [6:0]  func7  = instr[31:25];

    //=================================================================
    //  三、控制信号
    //=================================================================
    wire [2:0] extop;       // 立即数类型
    wire       regwr;       // 寄存器堆写使能
    wire       aluasrc;     // ALU A 选择：0=rs1, 1=PC
    wire [1:0] alubsrc;     // ALU B 选择：00=rs2, 01=imm, 10=常数4
    wire [3:0] aluctr;      // ALU 操作
    wire [2:0] branch;      // 跳转类型
    wire       memtoreg;    // 写回选择：0=ALU, 1=数据存储器
    wire       memwr;       // 数据存储器写使能
    wire [2:0] memop;       // 访存类型

    ctrl_gen u_ctrl (
        .opcode  (opcode),
        .func3   (func3),
        .func7   (func7),
        .extop   (extop),
        .regwr   (regwr),
        .aluasrc (aluasrc),
        .alubsrc (alubsrc),
        .aluctr  (aluctr),
        .branch  (branch),
        .memtoreg(memtoreg),
        .memwr   (memwr),
        .memop   (memop)
    );

    //=================================================================
    //  四、立即数生成
    //=================================================================
    wire [31:0] imm;

    imm_gen u_imm (
        .instr(instr),
        .extop(extop),
        .imm  (imm)
    );

    //=================================================================
    //  五、寄存器堆
    //=================================================================
    wire [31:0] busa;       // rs1
    wire [31:0] busb;       // rs2
    wire [31:0] busw;       // 写回数据

    // 实例名必须是 myregfile：课程 testbench 用
    // mycpu.myregfile.regs[regid] 直接看寄存器内容。
    regfile32 myregfile (
        .clk  (clock),
        .reset(reset),
        .regwr(regwr & ~reset & ~do_fetch),   // 复位/补取指周期不写
        .ra   (rs1),
        .rb   (rs2),
        .rw   (rd),
        .busw (busw),
        .busa (busa),
        .busb (busb)
    );

    //=================================================================
    //  六、ALU
    //=================================================================
    // ALU 输入端 A：rs1 或 PC（auipc / jal / jalr 用 PC）
    wire [31:0] alu_a = aluasrc ? pc : busa;

    // ALU 输入端 B：rs2 / 立即数 / 常数 4（jal、jalr 算 PC+4）
    wire [31:0] alu_b = (alubsrc == 2'b00) ? busb :
                        (alubsrc == 2'b01) ? imm  :
                                             32'd4;

    wire [31:0] aluout;
    wire        zero_flag;
    wire        less_flag;

    alu32 u_alu (
        .a      (alu_a),
        .b      (alu_b),
        .aluctr (aluctr),
        .aluout (aluout),
        .zero   (zero_flag),
        .less   (less_flag),
        .carry  (),
        .overflow()
    );

    //=================================================================
    //  七、跳转控制与 NextPC
    //=================================================================
    wire pcasrc;
    wire pcbsrc;

    branch_ctrl u_branch (
        .branch(branch),
        .zero  (zero_flag),
        .less  (less_flag),
        .pcasrc(pcasrc),
        .pcbsrc(pcbsrc)
    );

    // 专用 PC 加法器：A = 4 或 imm，B = PC 或 rs1
    wire [31:0] pc_add_a = pcasrc ? imm  : 32'd4;
    wire [31:0] pc_add_b = pcbsrc ? busa : pc;

    assign nextpc_raw = pc_add_a + pc_add_b;

    //=================================================================
    //  八、存储器接口
    //=================================================================
    assign dmemaddr   = aluout;             // 访存地址 = ALU 计算结果
    assign dmemdatain = busb;               // 写数据 = rs2
    assign dmemop     = memop;
    assign dmemwe     = memwr & ~reset & ~do_fetch;  // 复位/补取指期间不写

    // 数据存储器读放在周期中点（clock 下降沿），写放在周期边界（上升沿）
    assign dmemrdclk  = ~clock;
    assign dmemwrclk  = clock;

    //=================================================================
    //  九、写回
    //=================================================================
    assign busw = memtoreg ? dmemdataout : aluout;

    //=================================================================
    //  十、调试输出
    //=================================================================
    // 检查点在上升沿之后 1ns，此时 pc 已经是下一条指令的地址。
    assign dbgdata = pc;

endmodule


//=====================================================================
//  regfile32 : 32 个 32 位通用寄存器，双读单写
//
//  * 读：组合读，地址一变数据立刻出来（讲义要求）
//  * 写：时钟上升沿写
//  * x0 恒为 0：写侧 rw!=0 才写，读侧 ra/rb==0 直接返回 0
//  * reset 时全部清零（上板调试方便；官方测试集自己会 INIT_XREG）
//=====================================================================
module regfile32 (
    input  wire        clk,
    input  wire        reset,
    input  wire        regwr,
    input  wire [4:0]  ra,
    input  wire [4:0]  rb,
    input  wire [4:0]  rw,
    input  wire [31:0] busw,
    output wire [31:0] busa,
    output wire [31:0] busb
);

    // 数组名必须叫 regs：课程 testbench 访问 myregfile.regs
    reg [31:0] regs [0:31];

    // 仿真上电初值，避免 reset 之前的 X 传播
    integer i;
    initial begin
        for (i = 0; i < 32; i = i + 1)
            regs[i] = 32'd0;
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            for (i = 0; i < 32; i = i + 1)
                regs[i] <= 32'd0;
        end
        else if (regwr && (rw != 5'd0)) begin
            regs[rw] <= busw;
        end
    end

    assign busa = (ra == 5'd0) ? 32'd0 : regs[ra];
    assign busb = (rb == 5'd0) ? 32'd0 : regs[rb];

endmodule



//  alu32 : 32 位算术逻辑单元
//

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

    // 000 且 ALUctr[3]=1 -> 减法；010（slt/sltu）也要做减法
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
    wire signed [31:0] a_signed = a;
    wire [31:0] shl_res = a << b[4:0];
    wire [31:0] shr_res = a >> b[4:0];
    wire [31:0] sar_res = a_signed >>> b[4:0];

    // ---- 运算结果 ----
    always @(*) begin
        case (op)
            3'b000:  aluout = sum;                           // 加 / 减
            3'b001:  aluout = shl_res;                       // 左移
            3'b010:  aluout = {31'b0, less_sel};             // slt / sltu
            3'b011:  aluout = b;                             // 直通 B
            3'b100:  aluout = a ^ b;                         // 异或
            3'b101:  aluout = aluctr[3] ? sar_res : shr_res; // 算术/逻辑右移
            3'b110:  aluout = a | b;                         // 或
            3'b111:  aluout = a & b;                         // 与
            default: aluout = 32'd0;
        endcase
    end

    // 分支用相等标志：和 ALU 当前做什么运算无关
    assign zero     = (a == b);
    assign less     = less_sel;
    assign carry    = cout;
    assign overflow = (a[31] == b_op[31]) && (sum[31] != a[31]);

endmodule


//=====================================================================
//  imm_gen : 立即数生成器
//
//  五种立即数（讲义 9.2.2.3），全部按 instr[31] 符号扩展：
//
//    immI = {{20{instr[31]}}, instr[31:20]}
//    immU = {instr[31:12], 12'b0}
//    immS = {{20{instr[31]}}, instr[31:25], instr[11:7]}
//    immB = {{20{instr[31]}}, instr[7], instr[30:25], instr[11:8], 1'b0}
//    immJ = {{12{instr[31]}}, instr[19:12], instr[20], instr[30:21], 1'b0}
//
//  ExtOP 选择（讲义表 9-9）：
//    000 immI   001 immU   010 immS   011 immB   100 immJ
//=====================================================================
module imm_gen (
    input  wire [31:0] instr,
    input  wire [2:0]  extop,
    output reg  [31:0] imm
);

    wire [31:0] imm_i = {{20{instr[31]}}, instr[31:20]};
    wire [31:0] imm_u = {instr[31:12], 12'b0};
    wire [31:0] imm_s = {{20{instr[31]}}, instr[31:25], instr[11:7]};
    wire [31:0] imm_b = {{20{instr[31]}}, instr[7], instr[30:25],
                         instr[11:8], 1'b0};
    wire [31:0] imm_j = {{12{instr[31]}}, instr[19:12], instr[20],
                         instr[30:21], 1'b0};

    always @(*) begin
        case (extop)
            3'b000:  imm = imm_i;
            3'b001:  imm = imm_u;
            3'b010:  imm = imm_s;
            3'b011:  imm = imm_b;
            3'b100:  imm = imm_j;
            default: imm = 32'd0;
        endcase
    end

endmodule


//=====================================================================
//  ctrl_gen : 控制信号生成器
//

module ctrl_gen (
    input  wire [6:0] opcode,
    input  wire [2:0] func3,
    input  wire [6:0] func7,

    output reg  [2:0] extop,
    output reg        regwr,
    output reg        aluasrc,
    output reg  [1:0] alubsrc,
    output reg  [3:0] aluctr,
    output reg  [2:0] branch,
    output reg        memtoreg,
    output reg        memwr,
    output reg  [2:0] memop
);

    wire [4:0] op5  = opcode[6:2];
    wire       f7b5 = func7[5];

    always @(*) begin
        // ---- 默认：nop（PC+4，不写任何状态）----
        extop    = 3'b000;
        regwr    = 1'b0;
        aluasrc  = 1'b0;
        alubsrc  = 2'b00;
        aluctr   = 4'b0000;
        branch   = 3'b000;
        memtoreg = 1'b0;
        memwr    = 1'b0;
        memop    = 3'b000;

        case (op5)
            //---------------------------------------------------------
            // lui rd, imm20 : rd = immU
            // ALU 用"直通 B"，B 选立即数
            //---------------------------------------------------------
            5'b01101: begin
                extop   = 3'b001;
                regwr   = 1'b1;
                alubsrc = 2'b01;
                aluctr  = 4'b0011;
            end

            //---------------------------------------------------------
            // auipc rd, imm20 : rd = PC + immU
            //---------------------------------------------------------
            5'b00101: begin
                extop   = 3'b001;
                regwr   = 1'b1;
                aluasrc = 1'b1;      // A = PC
                alubsrc = 2'b01;     // B = imm
                aluctr  = 4'b0000;
            end

            //---------------------------------------------------------
            // OP-IMM : addi/slti/sltiu/xori/ori/andi/slli/srli/srai
            //---------------------------------------------------------
            5'b00100: begin
                extop   = 3'b000;    // immI
                regwr   = 1'b1;
                alubsrc = 2'b01;     // B = imm
                case (func3)
                    3'b000: aluctr = 4'b0000;                     // addi
                    3'b010: aluctr = 4'b0010;                     // slti
                    3'b011: aluctr = 4'b1010;                     // sltiu
                    3'b100: aluctr = 4'b0100;                     // xori
                    3'b110: aluctr = 4'b0110;                     // ori
                    3'b111: aluctr = 4'b0111;                     // andi
                    3'b001: aluctr = 4'b0001;                     // slli
                    3'b101: aluctr = f7b5 ? 4'b1101 : 4'b0101;    // srai/srli
                    default: aluctr = 4'b0000;
                endcase
            end

            //---------------------------------------------------------
            // OP : add/sub/sll/slt/sltu/xor/srl/sra/or/and
            //---------------------------------------------------------
            5'b01100: begin
                regwr   = 1'b1;
                alubsrc = 2'b00;     // B = rs2
                case (func3)
                    3'b000: aluctr = f7b5 ? 4'b1000 : 4'b0000;    // sub/add
                    3'b001: aluctr = 4'b0001;                     // sll
                    3'b010: aluctr = 4'b0010;                     // slt
                    3'b011: aluctr = 4'b1010;                     // sltu
                    3'b100: aluctr = 4'b0100;                     // xor
                    3'b101: aluctr = f7b5 ? 4'b1101 : 4'b0101;    // sra/srl
                    3'b110: aluctr = 4'b0110;                     // or
                    3'b111: aluctr = 4'b0111;                     // and
                    default: aluctr = 4'b0000;
                endcase
            end

            //---------------------------------------------------------
            // jal rd, imm20 :
            //   rd   = PC + 4       （ALU: A=PC, B=4, add）
            //   NextPC = PC + immJ  （Branch=001）
            //---------------------------------------------------------
            5'b11011: begin
                extop   = 3'b100;    // immJ
                regwr   = 1'b1;
                aluasrc = 1'b1;      // A = PC
                alubsrc = 2'b10;     // B = 4
                aluctr  = 4'b0000;
                branch  = 3'b001;
            end

            //---------------------------------------------------------
            // jalr rd, rs1, imm12 :
            //   rd   = PC + 4
            //   NextPC = rs1 + immI （Branch=010，PC 加法器 B 选 rs1）
            //---------------------------------------------------------
            5'b11001: begin
                extop   = 3'b000;    // immI
                regwr   = 1'b1;
                aluasrc = 1'b1;      // A = PC
                alubsrc = 2'b10;     // B = 4
                aluctr  = 4'b0000;
                branch  = 3'b010;
            end

            //---------------------------------------------------------
            // BRANCH : beq/bne/blt/bge/bltu/bgeu
            //   ALU 只负责比较（不写回）
            //   Branch 编码见讲义表 9-12
            //---------------------------------------------------------
            5'b11000: begin
                extop   = 3'b011;    // immB
                regwr   = 1'b0;
                aluasrc = 1'b0;      // A = rs1
                alubsrc = 2'b00;     // B = rs2
                case (func3)
                    3'b000: begin branch = 3'b100; aluctr = 4'b0010; end // beq
                    3'b001: begin branch = 3'b101; aluctr = 4'b0010; end // bne
                    3'b100: begin branch = 3'b110; aluctr = 4'b0010; end // blt
                    3'b101: begin branch = 3'b111; aluctr = 4'b0010; end // bge
                    3'b110: begin branch = 3'b110; aluctr = 4'b1010; end // bltu
                    3'b111: begin branch = 3'b111; aluctr = 4'b1010; end // bgeu
                    default: begin branch = 3'b000; aluctr = 4'b0010; end
                endcase
            end

            //---------------------------------------------------------
            // LOAD : lb/lh/lw/lbu/lhu
            //   地址 = rs1 + immI；MemOP = func3
            //---------------------------------------------------------
            5'b00000: begin
                extop    = 3'b000;   // immI
                regwr    = 1'b1;
                alubsrc  = 2'b01;    // B = imm
                aluctr   = 4'b0000;  // 加法
                memtoreg = 1'b1;     // 写回数据来自存储器
                memop    = func3;
            end

            //---------------------------------------------------------
            // STORE : sb/sh/sw
            //   地址 = rs1 + immS；MemOP = func3
            //---------------------------------------------------------
            5'b01000: begin
                extop   = 3'b010;    // immS
                regwr   = 1'b0;
                alubsrc = 2'b01;     // B = imm
                aluctr  = 4'b0000;   // 加法
                memwr   = 1'b1;
                memop   = func3;
            end

            default: ;   // nop
        endcase
    end

endmodule


//=====================================================================
//  branch_ctrl : 跳转控制
module branch_ctrl (
    input  wire [2:0] branch,
    input  wire       zero,
    input  wire       less,
    output reg        pcasrc,
    output reg        pcbsrc
);

    reg take;

    always @(*) begin
        take = 1'b0;
        case (branch)
            3'b001:  take = 1'b1;          // jal
            3'b100:  take = zero;          // beq
            3'b101:  take = ~zero;         // bne
            3'b110:  take = less;          // blt / bltu
            3'b111:  take = ~less;         // bge / bgeu
            default: take = 1'b0;          // 000 顺序执行、010 由下面单独处理
        endcase

        pcasrc = take | (branch == 3'b010);  // 010: rs1+imm，A 选 imm
        pcbsrc = (branch == 3'b010);         // 010: B 选 rs1
    end

endmodule

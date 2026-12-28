`timescale 1ns / 1ps
//=====================================================================
//  rv32ip : RV32I five-stage pipeline CPU (IF / ID / EX / MEM / WB)
//
//  Pipeline registers (bit layouts follow the lab manual):
//    IF_ID  [63:32] PC, [31:0] instruction               (64 bit)
//    ID_EX  PC(32) imm(32) rs1data(32) rs2data(32)
//           rs1(5) rs2(5) rd(5)
//           EX ctrl(10) MEM ctrl(4) WB ctrl(2)           (159 bit)
//    EX_MEM ALUResult(32) rs2data(32) rd(5)
//           MEM ctrl(4) WB ctrl(2)                       (75 bit)
//    MEM_WB ALUResult(32) MemOut(32) rd(5) WB ctrl(2)    (71 bit)
//
//  Timing contract (course testbench steps on the rising edge):
//    * IF/ID latches IDATAOUT at the rising edge; the instruction memory
//      is addressed by "NextPC" (PC+4, or Branchtarget on a redirect),
//      which compensates the one-cycle synchronous read latency.
//    * Branch/jump resolution is in EX.  On a taken redirect the rising
//      edge updates PC, flushes IF/ID and ID/EX, and IDATAOUT for the
//      target is already being sampled (imemaddr = Branchtarget).
//    * Register-file write happens at the rising edge that ends WB, so a
//      producer in WB is visible to ID through an explicit WB->ID bypass.
//    * Data memory: read on the falling edge (mid MEM), write on the
//      rising edge (end of MEM).
//
//  Hazards:
//    * data: EX/MEM -> EX and MEM/WB -> EX forwarding, WB -> ID bypass
//    * load-use: one-cycle stall (freeze PC/IF_ID/ID_EX, bubble EX/MEM)
//      with WB->EX results captured into the frozen ID_EX operands
//    * control: flush IF/ID and ID/EX on an EX-stage redirect
//=====================================================================
module rv32ip (
    input  wire        clock,
    input  wire        reset,          // active high

    // instruction memory
    output wire [31:0] imemaddr,       // byte address
    input  wire [31:0] imemdataout,
    output wire        imemclk,

    // data memory
    output wire [31:0] dmemaddr,
    input  wire [31:0] dmemdataout,
    output wire [31:0] dmemdatain,
    output wire        dmemrdclk,
    output wire        dmemwrclk,
    output wire [2:0]  dmemop,
    output wire        dmemwe,

    // debug: current PC
    output wire [31:0] dbgdata
);

    //=================================================================
    //  IF : PC and instruction memory
    //=================================================================
    wire [31:0] pc;
    reg  [31:0] pc_reg;
    assign pc = pc_reg;

    // ------------------------------------------------------------------
    //  After a reset that is released without any clock edge (board
    //  single-step), the memory output is stale.  do_fetch forces one
    //  dummy fetch of address 0 and flushes IF_ID, exactly like lab9.
    // ------------------------------------------------------------------
    reg rst_hist;
    reg fetched;
    initial begin
        rst_hist = 1'b0;
        fetched  = 1'b0;
    end
    always @(posedge clock) rst_hist <= reset;
    always @(posedge clock or posedge reset) begin
        if (reset) fetched <= 1'b0;
        else       fetched <= 1'b1;
    end
    wire do_fetch = reset | (~rst_hist & ~fetched);

    wire [31:0] IF_btarget;            // from EX
    wire        IF_pcsrc;              // from EX (already gated by stall)
    wire        load_use;              // load-use hazard (assigned below)

    wire [31:0] pc_plus4 = pc + 32'd4;

    // NextPC is also the instruction-memory address: the synchronous
    // memory samples it at this rising edge, i.e. the instruction for
    // the *next* cycle.  On a redirect the target is sampled immediately.
    // On a load-use stall the PC is frozen, so the fetch address must
    // stay at PC as well -- otherwise the instruction at PC would be
    // skipped by the prefetch (PC+4).
    wire [31:0] nextpc = do_fetch ? 32'd0 :
                         (load_use ? pc :
                         (IF_pcsrc ? IF_btarget : pc_plus4));

    assign imemaddr = nextpc;
    assign imemclk  = clock;

    //=================================================================
    //  IF/ID pipeline register
    //=================================================================
    reg [63:0] IF_ID;                  // [63:32] PC, [31:0] instruction

    // Instruction visible to the testbench: the registered ID-stage
    // instruction (course requirement: mycpu.instr may be ID stage).
    wire [31:0] instr = IF_ID[31:0];

    wire [31:0] ID_pc    = IF_ID[63:32];
    wire [31:0] ID_instr = IF_ID[31:0];

    wire [6:0]  ID_op    = ID_instr[6:0];
    wire [4:0]  ID_rs1   = ID_instr[19:15];
    wire [4:0]  ID_rs2   = ID_instr[24:20];
    wire [4:0]  ID_rd    = ID_instr[11:7];
    wire [2:0]  ID_func3 = ID_instr[14:12];
    wire [6:0]  ID_func7 = ID_instr[31:25];

    //=================================================================
    //  ID : control, immediate, register read
    //=================================================================
    wire [2:0] ID_extop;
    wire       ID_regwr;
    wire       ID_aluasrc;
    wire [1:0] ID_alubsrc;
    wire [3:0] ID_aluctr;
    wire [2:0] ID_branch;
    wire       ID_memtoreg;
    wire       ID_memwr;
    wire [2:0] ID_memop;

    ctrl_gen u_ctrl (
        .opcode  (ID_op),
        .func3   (ID_func3),
        .func7   (ID_func7),
        .extop   (ID_extop),
        .regwr   (ID_regwr),
        .aluasrc (ID_aluasrc),
        .alubsrc (ID_alubsrc),
        .aluctr  (ID_aluctr),
        .branch  (ID_branch),
        .memtoreg(ID_memtoreg),
        .memwr   (ID_memwr),
        .memop   (ID_memop)
    );

    wire [31:0] ID_imm;
    imm_gen u_imm (
        .instr(ID_instr),
        .extop(ID_extop),
        .imm  (ID_imm)
    );

    //=================================================================
    //  ID_EX pipeline register (159 bit)
    //=================================================================
    reg [158:0] ID_EX;

    wire [31:0] EX_pc       = ID_EX[158:127];
    wire [31:0] EX_imm      = ID_EX[126:95];
    wire [31:0] EX_rs1data  = ID_EX[94:63];
    wire [31:0] EX_rs2data  = ID_EX[62:31];
    wire [4:0]  EX_rs1      = ID_EX[30:26];
    wire [4:0]  EX_rs2      = ID_EX[25:21];
    wire [4:0]  EX_rd       = ID_EX[20:16];
    wire [2:0]  EX_branch   = ID_EX[15:13];
    wire        EX_aluasrc  = ID_EX[12];
    wire [1:0]  EX_alubsrc  = ID_EX[11:10];
    wire [3:0]  EX_aluctr   = ID_EX[9:6];
    wire [2:0]  EX_memop    = ID_EX[5:3];
    wire        EX_memwr    = ID_EX[2];
    wire        EX_regwr    = ID_EX[1];
    wire        EX_memtoreg = ID_EX[0];

    //=================================================================
    //  EX_MEM / MEM_WB pipeline registers and their field views
    //=================================================================
    reg [74:0] EX_MEM;
    wire [31:0] MEM_aluresult = EX_MEM[74:43];
    wire [31:0] MEM_rs2data   = EX_MEM[42:11];
    wire [4:0]  MEM_rd        = EX_MEM[10:6];
    wire [2:0]  MEM_memop     = EX_MEM[5:3];
    wire        MEM_memwr     = EX_MEM[2];
    wire        MEM_regwr     = EX_MEM[1];
    wire        MEM_memtoreg  = EX_MEM[0];

    reg [70:0] MEM_WB;
    wire [31:0] WB_aluresult  = MEM_WB[70:39];
    wire [31:0] WB_memout     = MEM_WB[38:7];
    wire [4:0]  WB_rd         = MEM_WB[6:2];
    wire        WB_regwr      = MEM_WB[1];
    wire        WB_memtoreg   = MEM_WB[0];

    wire [31:0] WB_wdata = WB_memtoreg ? WB_memout : WB_aluresult;

    //=================================================================
    //  Register file (instance/array names are required by the
    //  course testbench: mycpu.myregfile.regs)
    //=================================================================
    wire [31:0] rf_busa, rf_busb;

    // WB->ID bypass: the producer in WB writes at the same rising edge
    // at which ID_EX latches, so ID must see the new value combinationally.
    wire [31:0] id_rs1data = (WB_regwr && (WB_rd != 5'd0) && (WB_rd == ID_rs1))
                             ? WB_wdata : rf_busa;
    wire [31:0] id_rs2data = (WB_regwr && (WB_rd != 5'd0) && (WB_rd == ID_rs2))
                             ? WB_wdata : rf_busb;

    regfile32 myregfile (
        .clk  (clock),
        .reset(reset),
        .regwr(WB_regwr),
        .ra   (ID_rs1),
        .rb   (ID_rs2),
        .rw   (WB_rd),
        .busw (WB_wdata),
        .busa (rf_busa),
        .busb (rf_busb)
    );

    //=================================================================
    //  EX : forwarding, ALU, branch/jump resolution
    //=================================================================
    // MEM->EX has priority over WB->EX.  A load in MEM has no data in
    // EX_MEM (only its address), so loads are excluded here; that case
    // is covered by the load-use stall below.
    wire fwd1_mem = MEM_regwr && !MEM_memtoreg && (MEM_rd != 5'd0) &&
                    (MEM_rd == EX_rs1);
    wire fwd1_wb  = WB_regwr  && (WB_rd != 5'd0) && (WB_rd == EX_rs1);

    wire fwd2_mem = MEM_regwr && !MEM_memtoreg && (MEM_rd != 5'd0) &&
                    (MEM_rd == EX_rs2);
    wire fwd2_wb  = WB_regwr  && (WB_rd != 5'd0) && (WB_rd == EX_rs2);

    wire [31:0] ex_op1 = fwd1_mem ? MEM_aluresult :
                         fwd1_wb  ? WB_wdata     : EX_rs1data;
    wire [31:0] ex_op2 = fwd2_mem ? MEM_aluresult :
                         fwd2_wb  ? WB_wdata     : EX_rs2data;

    // A = rs1 or PC (auipc / jal / jalr)
    wire [31:0] ex_alu_a = EX_aluasrc ? EX_pc : ex_op1;
    // B = rs2 / immediate / constant 4
    wire [31:0] ex_alu_b = (EX_alubsrc == 2'b00) ? ex_op2 :
                           (EX_alubsrc == 2'b01) ? EX_imm : 32'd4;

    wire [31:0] ex_aluout;
    wire        ex_zero, ex_less;

    alu32 u_alu (
        .a      (ex_alu_a),
        .b      (ex_alu_b),
        .aluctr (EX_aluctr),
        .aluout (ex_aluout),
        .zero   (ex_zero),
        .less   (ex_less),
        .carry  (),
        .overflow()
    );

    // Branch condition + target
    reg ex_take;
    always @(*) begin
        case (EX_branch)
            3'b001:  ex_take = 1'b1;       // jal
            3'b010:  ex_take = 1'b1;       // jalr
            3'b100:  ex_take = ex_zero;    // beq
            3'b101:  ex_take = ~ex_zero;   // bne
            3'b110:  ex_take = ex_less;    // blt / bltu
            3'b111:  ex_take = ~ex_less;   // bge / bgeu
            default: ex_take = 1'b0;
        endcase
    end

    wire ex_branchsel = (EX_branch == 3'b010);   // jalr: rs1+imm

    assign IF_btarget = (ex_branchsel ? ex_op1 : EX_pc) + EX_imm;

    //=================================================================
    //  Load-use hazard detection
    //=================================================================
    // The instruction in MEM is a load and the instruction in EX reads
    // its destination: freeze IF/ID/EX for one cycle, insert a bubble
    // into EX_MEM, and let WB->EX forwarding supply the data next cycle.
    assign load_use = MEM_regwr && MEM_memtoreg && (MEM_rd != 5'd0) &&
                      ((MEM_rd == EX_rs1) || (MEM_rd == EX_rs2));

    // A stalled branch must not redirect (its result used stale data);
    // suppress the flush/PC update and re-execute it after the stall.
    assign IF_pcsrc = ex_take & ~load_use;

    //=================================================================
    //  Pipeline register update
    //=================================================================
    // Values captured into the frozen ID_EX during a load-use stall:
    // a producer that is in WB at the stall edge will leave the pipeline
    // before EX re-executes, so its result must be latched now.
    wire [31:0] stall_cap1 = (WB_regwr && (WB_rd != 5'd0) &&
                              (WB_rd == EX_rs1)) ? WB_wdata : EX_rs1data;
    wire [31:0] stall_cap2 = (WB_regwr && (WB_rd != 5'd0) &&
                              (WB_rd == EX_rs2)) ? WB_wdata : EX_rs2data;

    always @(posedge clock or posedge reset) begin
        if (reset)
            pc_reg <= 32'd0;
        else if (!load_use)
            pc_reg <= nextpc;
    end

    always @(posedge clock or posedge reset) begin
        if (reset)
            IF_ID <= 64'd0;
        else if (load_use)
            IF_ID <= IF_ID;                       // stall
        else if (do_fetch || IF_pcsrc)
            IF_ID <= 64'd0;                       // flush: NOP
        else
            IF_ID <= {pc, imemdataout};
    end

    always @(posedge clock or posedge reset) begin
        if (reset)
            ID_EX <= 159'd0;
        else if (load_use) begin
            // keep everything, but update operands that WB can supply now
            ID_EX <= {ID_EX[158:95], stall_cap1, stall_cap2, ID_EX[30:0]};
        end
        else if (do_fetch || IF_pcsrc)
            ID_EX <= 159'd0;                      // flush: NOP
        else
            ID_EX <= {ID_pc, ID_imm, id_rs1data, id_rs2data,
                      ID_rs1, ID_rs2, ID_rd,
                      ID_branch, ID_aluasrc, ID_alubsrc, ID_aluctr,
                      ID_memop, ID_memwr, ID_regwr, ID_memtoreg};
    end

    always @(posedge clock or posedge reset) begin
        if (reset)
            EX_MEM <= 75'd0;
        else if (load_use)
            EX_MEM <= 75'd0;                      // EX result is discarded
        else
            EX_MEM <= {ex_aluout, ex_op2, EX_rd,
                       EX_memop, EX_memwr, EX_regwr, EX_memtoreg};
    end

    always @(posedge clock or posedge reset) begin
        if (reset)
            MEM_WB <= 71'd0;
        else
            MEM_WB <= {MEM_aluresult, dmemdataout, MEM_rd,
                       MEM_regwr, MEM_memtoreg};
    end

    //=================================================================
    //  MEM interface
    //=================================================================
    assign dmemaddr   = MEM_aluresult;
    assign dmemdatain = MEM_rs2data;
    assign dmemop     = MEM_memop;
    assign dmemwe     = MEM_memwr & ~reset;

    // read half a cycle early (falling edge), write at the cycle boundary
    assign dmemrdclk  = ~clock;
    assign dmemwrclk  = clock;

    //=================================================================
    //  Debug
    //=================================================================
    assign dbgdata = pc;

endmodule


//=====================================================================
//  regfile32 : 32 x 32 register file, two async reads, one sync write
//  x0 reads 0 and ignores writes.  Array name "regs" is required by
//  the course testbench (mycpu.myregfile.regs[regid]).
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

    reg [31:0] regs [0:31];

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


//=====================================================================
//  alu32 : 32-bit ALU
//  ALUctr[3] selects unsigned (sltu / bltu / bgeu / srli semantics)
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

    wire is_sub = ((op == 3'b000) && aluctr[3]) || (op == 3'b010);

    wire [31:0] b_op  = is_sub ? ~b : b;
    wire [32:0] sum33 = {1'b0, a} + {1'b0, b_op} + is_sub;
    wire [31:0] sum   = sum33[31:0];
    wire        cout  = sum33[32];

    wire less_signed   = (a[31] != b[31]) ? a[31] : sum[31];
    wire less_unsigned = ~cout;
    wire less_sel      = aluctr[3] ? less_unsigned : less_signed;

    wire signed [31:0] a_signed = a;
    wire [31:0] shl_res = a << b[4:0];
    wire [31:0] shr_res = a >> b[4:0];
    wire [31:0] sar_res = a_signed >>> b[4:0];

    always @(*) begin
        case (op)
            3'b000:  aluout = sum;
            3'b001:  aluout = shl_res;
            3'b010:  aluout = {31'b0, less_sel};
            3'b011:  aluout = b;
            3'b100:  aluout = a ^ b;
            3'b101:  aluout = aluctr[3] ? sar_res : shr_res;
            3'b110:  aluout = a | b;
            3'b111:  aluout = a & b;
            default: aluout = 32'd0;
        endcase
    end

    assign zero     = (a == b);
    assign less     = less_sel;
    assign carry    = cout;
    assign overflow = (a[31] == b_op[31]) && (sum[31] != a[31]);

endmodule


//=====================================================================
//  imm_gen : I / U / S / B / J immediate generation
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
//  ctrl_gen : control-signal generation (same encoding as lab9)
//    ExtOP: 000 I, 001 U, 010 S, 011 B, 100 J
//    Branch: 001 jal, 010 jalr, 100 beq, 101 bne, 110 blt(u), 111 bge(u)
//=====================================================================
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
        extop    = 3'b000;
        regwr    = 1'b0;
        aluasrc  = 1'b0;
        alubsrc  = 2'b00;
        aluctr   = 4'b0000;
        branch   = 3'b000;
        memtoreg = 1'b0;
        memwr    = 1'b0;
        memop    = 3'b000;

        // All-zero instruction (pipeline bubble) must decode as NOP:
        // 0x00000000 would otherwise look like "lb x0, 0(x0)".
        if (opcode == 7'b0000000) begin
            extop    = 3'b000;
            regwr    = 1'b0;
            aluasrc  = 1'b0;
            alubsrc  = 2'b00;
            aluctr   = 4'b0000;
            branch   = 3'b000;
            memtoreg = 1'b0;
            memwr    = 1'b0;
            memop    = 3'b000;
        end
        else case (op5)
            // lui
            5'b01101: begin
                extop   = 3'b001;
                regwr   = 1'b1;
                alubsrc = 2'b01;
                aluctr  = 4'b0011;
            end

            // auipc
            5'b00101: begin
                extop   = 3'b001;
                regwr   = 1'b1;
                aluasrc = 1'b1;
                alubsrc = 2'b01;
                aluctr  = 4'b0000;
            end

            // OP-IMM
            5'b00100: begin
                extop   = 3'b000;
                regwr   = 1'b1;
                alubsrc = 2'b01;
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

            // OP
            5'b01100: begin
                regwr   = 1'b1;
                alubsrc = 2'b00;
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

            // jal
            5'b11011: begin
                extop   = 3'b100;
                regwr   = 1'b1;
                aluasrc = 1'b1;
                alubsrc = 2'b10;
                aluctr  = 4'b0000;
                branch  = 3'b001;
            end

            // jalr
            5'b11001: begin
                extop   = 3'b000;
                regwr   = 1'b1;
                aluasrc = 1'b1;
                alubsrc = 2'b10;
                aluctr  = 4'b0000;
                branch  = 3'b010;
            end

            // BRANCH
            5'b11000: begin
                extop   = 3'b011;
                regwr   = 1'b0;
                aluasrc = 1'b0;
                alubsrc = 2'b00;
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

            // LOAD
            5'b00000: begin
                extop    = 3'b000;
                regwr    = 1'b1;
                alubsrc  = 2'b01;
                aluctr   = 4'b0000;
                memtoreg = 1'b1;
                memop    = func3;
            end

            // STORE
            5'b01000: begin
                extop   = 3'b010;
                regwr   = 1'b0;
                alubsrc = 2'b01;
                aluctr  = 4'b0000;
                memwr   = 1'b1;
                memop   = func3;
            end

            default: ;   // nop
        endcase
    end

endmodule

`timescale 1ns / 1ps

module rv32ip (
    input  wire        clock,
    input  wire        reset,          

    
    output wire [31:0] imemaddr,       
    input  wire [31:0] imemdataout,
    output wire        imemclk,

    
    output wire [31:0] dmemaddr,
    input  wire [31:0] dmemdataout,
    output wire [31:0] dmemdatain,
    output wire        dmemrdclk,
    output wire        dmemwrclk,
    output wire [2:0]  dmemop,
    output wire        dmemwe,

   
    input  wire [31:0] mtime,          
    input  wire        mem_stall,      
    output wire [31:0] dbgdata
);

    
    wire [31:0] pc;
    reg  [31:0] pc_reg;
    assign pc = pc_reg;

 
    reg rst_hist;
    reg fetched;
    initial begin
        rst_hist = 1'b0;
        fetched  = 1'b0;
    end
    always @(posedge clock) rst_hist <= reset;
    always @(posedge clock) begin
        if (reset) fetched <= 1'b0;
        else       fetched <= 1'b1;
    end
    wire do_fetch = reset | (~rst_hist & ~fetched);

    
    
    
    reg [31:0] csr_mstatus;
    reg [31:0] csr_mie;
    reg [31:0] csr_mtvec;
    reg [31:0] csr_mscratch;
    reg [31:0] csr_mepc;
    reg [31:0] csr_mcause;
    reg [31:0] csr_mtval;
    reg [31:0] csr_mtimecmp;

    wire        timer_pending = (mtime >= csr_mtimecmp);
    wire [31:0] csr_mip = {24'd0, timer_pending, 7'd0};

    reg        csr_wb_pending;
    reg [4:0]  csr_wb_rd_r;
    reg [31:0] csr_wb_data_r;
    reg [11:0] csr_addr_q;
    reg [4:0]  csr_rd_q;
    reg [31:0] csr_pc_q;
    reg [31:0] csr_old_q;
    reg [31:0] csr_new_q;
    reg        csr_we_q;

    wire csr_busy  = csr_wb_pending;
    wire csr_wb_we = csr_wb_pending;
    wire [4:0]  csr_wb_rd   = csr_wb_rd_r;
    wire [31:0] csr_wb_data = csr_wb_data_r;

    initial begin
        csr_wb_pending = 1'b0;
        csr_mstatus  = 32'd0;
        csr_mie      = 32'd0;
        csr_mtvec    = 32'd0;
        csr_mscratch = 32'd0;
        csr_mepc     = 32'd0;
        csr_mcause   = 32'd0;
        csr_mtval    = 32'd0;
        csr_mtimecmp = 32'hffffffff;
    end

    wire [31:0] IF_btarget;            
    wire        IF_pcsrc;              
    wire        load_use;          
    wire        csr_src_hazard;
    wire        csr_start;
    wire        redirect;
    wire [31:0] redirect_pc;

    wire [31:0] pc_plus4 = pc + 32'd4;

   
    wire [31:0] nextpc = do_fetch ? 32'd0 :
                         (redirect ? redirect_pc :
                         ((load_use || csr_src_hazard || mem_stall) ? pc :
                         (IF_pcsrc ? IF_btarget : pc_plus4)));

    assign imemaddr = nextpc;
    assign imemclk  = clock;


    reg [63:0] IF_ID;                  

    wire [31:0] instr = IF_ID[31:0];

    wire [31:0] ID_pc    = IF_ID[63:32];
    wire [31:0] ID_instr = IF_ID[31:0];

    wire [6:0]  ID_op    = ID_instr[6:0];
    wire [4:0]  ID_rs1   = ID_instr[19:15];
    wire [4:0]  ID_rs2   = ID_instr[24:20];
    wire [4:0]  ID_rd    = ID_instr[11:7];
    wire [2:0]  ID_func3 = ID_instr[14:12];
    wire [6:0]  ID_func7 = ID_instr[31:25];

    wire ID_is_csr   = (ID_op == 7'b1110011) && (ID_func3 != 3'b000);
    wire ID_is_mret  = (ID_op == 7'b1110011) && (ID_func3 == 3'b000) &&
                       (ID_instr[31:20] == 12'h302);
    wire ID_is_ecall = (ID_op == 7'b1110011) && (ID_func3 == 3'b000) &&
                       (ID_instr[31:20] == 12'h000);
    wire ID_is_ebrk  = (ID_op == 7'b1110011) && (ID_func3 == 3'b000) &&
                       (ID_instr[31:20] == 12'h001);
    wire ID_valid    = (IF_ID[31:0] != 32'd0);

    reg [31:0] csr_rdata;
    always @(*) begin
        case (ID_instr[31:20])
            12'h300: csr_rdata = csr_mstatus;
            12'h304: csr_rdata = csr_mie;
            12'h305: csr_rdata = csr_mtvec;
            12'h340: csr_rdata = csr_mscratch;
            12'h341: csr_rdata = csr_mepc;
            12'h342: csr_rdata = csr_mcause;
            12'h343: csr_rdata = csr_mtval;
            12'h344: csr_rdata = csr_mip;
            12'h345: csr_rdata = csr_mtimecmp;
            12'hB01: csr_rdata = mtime;
            12'hF14: csr_rdata = 32'd0;
            default: csr_rdata = 32'd0;
        endcase
    end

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

   
    
    reg [158:0] ID_EX;
    reg [3:0] ex_m;
    wire id_is_m=(ID_op==7'b0110011 && ID_func7==7'b0000001);
    // Keep this instruction tag in lockstep with ID_EX, including redirects.
    always @(posedge clock)
        if(reset) ex_m<=0;
        else if(!mem_stall) begin
            if(redirect) ex_m<=0;
            else if(!load_use)
                ex_m<=(csr_src_hazard || csr_start || csr_busy || do_fetch || IF_pcsrc)
                       ? 4'd0 : {id_is_m,ID_func3};
        end

    wire [31:0] EX_pc       = ID_EX[158:127];
    wire [31:0] EX_imm      = ID_EX[126:95];
    wire [31:0] EX_rs1data  = ID_EX[94:63];
    wire [31:0] EX_rs2data  = ID_EX[62:31];
    wire [4:0]  EX_rs1      = ID_EX[30:26];
    wire [4:0]  EX_rs2      = ID_EX[25:21];
    wire [4:0]  EX_rd       = ID_EX[20:16];
    wire [31:0] ex_aluout;
    wire [2:0]  EX_branch   = ID_EX[15:13];
    wire        EX_aluasrc  = ID_EX[12];
    wire [1:0]  EX_alubsrc  = ID_EX[11:10];
    wire [3:0]  EX_aluctr   = ID_EX[9:6];
    wire [2:0]  EX_memop    = ID_EX[5:3];
    wire        EX_memwr    = ID_EX[2];
    wire        EX_regwr    = ID_EX[1];
    wire        EX_memtoreg = ID_EX[0];

    
    
    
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

   
    wire [31:0] rf_busa, rf_busb;


    wire [31:0] id_rs1data = (WB_regwr && (WB_rd != 5'd0) && (WB_rd == ID_rs1))
                             ? WB_wdata : rf_busa;
    wire [31:0] id_rs2data = (WB_regwr && (WB_rd != 5'd0) && (WB_rd == ID_rs2))
                             ? WB_wdata : rf_busb;

    
    
    
    wire [1:0]  csr_op  = ID_func3[1:0];   
    
    
    wire [31:0] csr_rs1_fwd =
        (EX_regwr && !EX_memtoreg && (EX_rd != 5'd0) && (EX_rd == ID_rs1))
            ? ex_aluout :
        (MEM_regwr && !MEM_memtoreg && (MEM_rd != 5'd0) && (MEM_rd == ID_rs1))
            ? MEM_aluresult : id_rs1data;
    wire [31:0] csr_src = ID_func3[2] ? {27'd0, ID_instr[19:15]} : csr_rs1_fwd;
    wire [31:0] csr_new = (csr_op == 2'b01) ? csr_src :
                          (csr_op == 2'b10) ? (csr_rdata |  csr_src) :
                          (csr_op == 2'b11) ? (csr_rdata & ~csr_src) : csr_rdata;
    wire        csr_do_write = (csr_op == 2'b01) ||
                               ((csr_op == 2'b10 || csr_op == 2'b11) && (csr_src != 32'd0));

    // CSR uses the register-file write port early. Drain older producers
    // before entering it, including a just-completed M instruction.
    assign csr_src_hazard = ID_is_csr && !IF_pcsrc && !load_use &&
                            (EX_regwr || MEM_regwr) && !csr_busy;
    assign csr_start = ID_is_csr && ID_valid && !csr_busy && !load_use &&
                     !IF_pcsrc && !csr_src_hazard;
    wire trap_take = timer_pending && csr_mstatus[3] && csr_mie[7] &&
                     ID_valid && !csr_busy && !load_use && !IF_pcsrc;
    wire mret_take = ID_is_mret && ID_valid && !csr_busy && !load_use && !IF_pcsrc;
    wire exc_take  = (ID_is_ecall || ID_is_ebrk) && ID_valid &&
                     !csr_busy && !load_use && !IF_pcsrc;

    assign redirect = trap_take || mret_take || exc_take || csr_wb_we;
    assign redirect_pc = trap_take ? {csr_mtvec[31:2], 2'b00} :
                         exc_take  ? {csr_mtvec[31:2], 2'b00} :
                         mret_take ? csr_mepc :
                         (csr_pc_q + 32'd4);

    always @(posedge clock) begin
        if (reset) begin
            csr_wb_pending <= 1'b0;
            csr_wb_rd_r    <= 5'd0;
            csr_wb_data_r  <= 32'd0;
            csr_mstatus    <= 32'd0;
            csr_mie        <= 32'd0;
            csr_mtvec      <= 32'd0;
            csr_mscratch   <= 32'd0;
            csr_mepc       <= 32'd0;
            csr_mcause     <= 32'd0;
            csr_mtval      <= 32'd0;
            csr_mtimecmp   <= 32'hffffffff;
        end
        else begin
            if (csr_wb_pending)
                csr_wb_pending <= 1'b0;      

            if (trap_take) begin
                csr_mepc   <= ID_pc;
                csr_mcause <= 32'h80000007;
                csr_mtval  <= 32'd0;
                csr_mstatus[7] <= csr_mstatus[3];
                csr_mstatus[3] <= 1'b0;
            end
            else if (exc_take) begin
                csr_mepc   <= ID_pc;
                csr_mcause <= ID_is_ebrk ? 32'd3 : 32'd11;
                csr_mtval  <= 32'd0;
                csr_mstatus[7] <= csr_mstatus[3];
                csr_mstatus[3] <= 1'b0;
            end
            else if (mret_take) begin
                csr_mstatus[3] <= csr_mstatus[7];
                csr_mstatus[7] <= 1'b1;
            end
            else if (csr_start) begin
                csr_wb_pending <= 1'b1;
                csr_pc_q       <= ID_pc;
                csr_wb_rd_r    <= ID_rd;
                csr_wb_data_r  <= csr_rdata;
                if (csr_do_write) begin
                    case (ID_instr[31:20])
                        12'h300: csr_mstatus  <= csr_new;
                        12'h304: csr_mie      <= csr_new;
                        12'h305: csr_mtvec    <= csr_new;
                        12'h340: csr_mscratch <= csr_new;
                        12'h341: csr_mepc     <= csr_new;
                        12'h342: csr_mcause   <= csr_new;
                        12'h343: csr_mtval    <= csr_new;
                        12'h345: csr_mtimecmp <= csr_new;
                        default: ;
                    endcase
                end
            end
        end
    end

    wire        rf_regwr = csr_wb_we ? 1'b1 : WB_regwr;
    wire [4:0]  rf_rd    = csr_wb_we ? csr_wb_rd : WB_rd;
    wire [31:0] rf_wdata = csr_wb_we ? csr_wb_data : WB_wdata;

    regfile32 myregfile (
        .clk  (clock),
        .reset(reset),
        .regwr(rf_regwr),
        .ra   (ID_rs1),
        .rb   (ID_rs2),
        .rw   (rf_rd),
        .busw (rf_wdata),
        .busa (rf_busa),
        .busb (rf_busb)
    );

   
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

    
    wire [31:0] ex_alu_a = EX_aluasrc ? EX_pc : ex_op1;
    
    wire [31:0] ex_alu_b = (EX_alubsrc == 2'b00) ? ex_op2 :
                           (EX_alubsrc == 2'b01) ? EX_imm : 32'd4;

    wire        ex_zero, ex_less;

    wire [31:0] base_result,m_result;
    wire m_ready,raw_load_use;
    rv32_muldiv u_m(.clk(clock),.reset(reset),.freeze(mem_stall),
        .valid(ex_m[3] && !raw_load_use),.op(ex_m[2:0]),
        .a(ex_op1),.b(ex_op2),.ready(m_ready),.result(m_result));
    assign ex_aluout=ex_m[3] ? m_result : base_result;
    alu32 u_alu (
        .a      (ex_alu_a),
        .b      (ex_alu_b),
        .aluctr (EX_aluctr),
        .aluout (base_result),
        .zero   (ex_zero),
        .less   (ex_less),
        .carry  (),
        .overflow()
    );

    
    reg ex_take;
    always @(*) begin
        case (EX_branch)
            3'b001:  ex_take = 1'b1;       
            3'b010:  ex_take = 1'b1;       
            3'b100:  ex_take = ex_zero;    
            3'b101:  ex_take = ~ex_zero;   
            3'b110:  ex_take = ex_less;    
            3'b111:  ex_take = ~ex_less;   
            default: ex_take = 1'b0;
        endcase
    end

    wire ex_branchsel = (EX_branch == 3'b010);   

    assign IF_btarget = (ex_branchsel ? ex_op1 : EX_pc) + EX_imm;

    
    
    
    assign raw_load_use = MEM_regwr && MEM_memtoreg && (MEM_rd != 5'd0) &&
                      ((MEM_rd == EX_rs1) || (MEM_rd == EX_rs2));
    // Hold PC/IF/ID/EX and inject a bubble into MEM on every wait cycle.
    assign load_use=raw_load_use || (ex_m[3] && !m_ready);

    assign IF_pcsrc = ex_take & ~load_use;

    
    
    wire [31:0] stall_cap1 = (WB_regwr && (WB_rd != 5'd0) &&
                              (WB_rd == EX_rs1)) ? WB_wdata : EX_rs1data;
    wire [31:0] stall_cap2 = (WB_regwr && (WB_rd != 5'd0) &&
                              (WB_rd == EX_rs2)) ? WB_wdata : EX_rs2data;

    always @(posedge clock) begin
        if (reset)
            pc_reg <= 32'd0;
        else if (mem_stall)
            pc_reg <= pc_reg;
        else if (redirect)
            pc_reg <= redirect_pc;
        else if (csr_busy || csr_start || csr_src_hazard)
            pc_reg <= pc;
        else if (!load_use)
            pc_reg <= nextpc;
    end

    always @(posedge clock) begin
        if (reset)
            IF_ID <= 64'd0;
        else if (mem_stall)
            IF_ID <= IF_ID;
        else if (redirect)
            IF_ID <= 64'd0;
        else if (csr_busy || csr_src_hazard)
            IF_ID <= IF_ID;                       
        else if (load_use)
            IF_ID <= IF_ID;                       
        else if (do_fetch || IF_pcsrc)
            IF_ID <= 64'd0;                       
        else
            IF_ID <= {pc, imemdataout};
    end

    always @(posedge clock) begin
        if (reset)
            ID_EX <= 159'd0;
        else if (mem_stall)
            ID_EX <= ID_EX;
        else if (redirect)
            ID_EX <= 159'd0;
        else if (csr_src_hazard)
            ID_EX <= 159'd0;                      
        else if (csr_start)
            ID_EX <= 159'd0;
        else if (csr_busy)
            ID_EX <= 159'd0;                      
        else if (load_use) begin
            
            ID_EX <= {ID_EX[158:95], stall_cap1, stall_cap2, ID_EX[30:0]};
        end
        else if (do_fetch || IF_pcsrc)
            ID_EX <= 159'd0;                      
        else
            ID_EX <= {ID_pc, ID_imm, id_rs1data, id_rs2data,
                      ID_rs1, ID_rs2, ID_rd,
                      ID_branch, ID_aluasrc, ID_alubsrc, ID_aluctr,
                      ID_memop, ID_memwr, ID_regwr, ID_memtoreg};
    end

    always @(posedge clock) begin
        if (reset)
            EX_MEM <= 75'd0;
        else if (mem_stall)
            EX_MEM <= EX_MEM;
        else if (load_use)
            EX_MEM <= 75'd0;                      
        else
            EX_MEM <= {ex_aluout, ex_op2, EX_rd,
                       EX_memop, EX_memwr, EX_regwr, EX_memtoreg};
    end

    always @(posedge clock) begin
        if (reset)
            MEM_WB <= 71'd0;
        else if (mem_stall)
            MEM_WB <= MEM_WB;
        else
            MEM_WB <= {MEM_aluresult, dmemdataout, MEM_rd,
                       MEM_regwr, MEM_memtoreg};
    end

    
    
    
    assign dmemaddr   = MEM_aluresult;
    assign dmemdatain = MEM_rs2data;
    assign dmemop     = MEM_memop;
    assign dmemwe     = MEM_memwr & ~reset;

    
    assign dmemrdclk  = ~clock;
    assign dmemwrclk  = clock;

    assign dbgdata = pc;

endmodule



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

    always @(posedge clk) begin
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
            
            5'b01101: begin
                extop   = 3'b001;
                regwr   = 1'b1;
                alubsrc = 2'b01;
                aluctr  = 4'b0011;
            end

            
            5'b00101: begin
                extop   = 3'b001;
                regwr   = 1'b1;
                aluasrc = 1'b1;
                alubsrc = 2'b01;
                aluctr  = 4'b0000;
            end

            
            5'b00100: begin
                extop   = 3'b000;
                regwr   = 1'b1;
                alubsrc = 2'b01;
                case (func3)
                    3'b000: aluctr = 4'b0000;                     
                    3'b010: aluctr = 4'b0010;                     
                    3'b011: aluctr = 4'b1010;                     
                    3'b100: aluctr = 4'b0100;                     
                    3'b110: aluctr = 4'b0110;                     
                    3'b111: aluctr = 4'b0111;                     
                    3'b001: aluctr = 4'b0001;                     
                    3'b101: aluctr = f7b5 ? 4'b1101 : 4'b0101;    
                    default: aluctr = 4'b0000;
                endcase
            end

            
            5'b01100: begin
                regwr   = 1'b1;
                alubsrc = 2'b00;
                case (func3)
                    3'b000: aluctr = f7b5 ? 4'b1000 : 4'b0000;    
                    3'b001: aluctr = 4'b0001;                     
                    3'b010: aluctr = 4'b0010;                     
                    3'b011: aluctr = 4'b1010;                     
                    3'b100: aluctr = 4'b0100;                     
                    3'b101: aluctr = f7b5 ? 4'b1101 : 4'b0101;    
                    3'b110: aluctr = 4'b0110;                     
                    3'b111: aluctr = 4'b0111;                     
                    default: aluctr = 4'b0000;
                endcase
            end

            
            5'b11011: begin
                extop   = 3'b100;
                regwr   = 1'b1;
                aluasrc = 1'b1;
                alubsrc = 2'b10;
                aluctr  = 4'b0000;
                branch  = 3'b001;
            end

            
            5'b11001: begin
                extop   = 3'b000;
                regwr   = 1'b1;
                aluasrc = 1'b1;
                alubsrc = 2'b10;
                aluctr  = 4'b0000;
                branch  = 3'b010;
            end

            
            5'b11000: begin
                extop   = 3'b011;
                regwr   = 1'b0;
                aluasrc = 1'b0;
                alubsrc = 2'b00;
                case (func3)
                    3'b000: begin branch = 3'b100; aluctr = 4'b0010; end 
                    3'b001: begin branch = 3'b101; aluctr = 4'b0010; end 
                    3'b100: begin branch = 3'b110; aluctr = 4'b0010; end 
                    3'b101: begin branch = 3'b111; aluctr = 4'b0010; end 
                    3'b110: begin branch = 3'b110; aluctr = 4'b1010; end 
                    3'b111: begin branch = 3'b111; aluctr = 4'b1010; end 
                    default: begin branch = 3'b000; aluctr = 4'b0010; end
                endcase
            end

            
            5'b00000: begin
                extop    = 3'b000;
                regwr    = 1'b1;
                alubsrc  = 2'b01;
                aluctr   = 4'b0000;
                memtoreg = 1'b1;
                memop    = func3;
            end

            
            5'b01000: begin
                extop   = 3'b010;
                regwr   = 1'b0;
                alubsrc = 2'b01;
                aluctr  = 4'b0000;
                memwr   = 1'b1;
                memop   = func3;
            end

            default: ;   
        endcase
    end

endmodule

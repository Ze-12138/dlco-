// Standalone CPU path test. Compile with rv32ip.v and rv32_muldiv.v.
// The instruction and data RAMs use the edges exported by the processor.
`timescale 1ns/1ps
module tb_pipeline;
    reg clk=0,reset=1;
    always #12.5 clk=~clk;
    wire [31:0] ia,da,din,pc;
    wire ic,rd,wr,we;
    wire [2:0] op;
    reg [31:0] ir=0,dout=0,rom[0:15],ram[0:3];
    integer n=0,stores=0,waits=0,mwait=0,branches=0,i;
    rv32ip dut(.clock(clk),.reset(reset),.imemaddr(ia),.imemdataout(ir),
       .imemclk(ic),.dmemaddr(da),.dmemdataout(dout),.dmemdatain(din),
       .dmemrdclk(rd),.dmemwrclk(wr),.dmemop(op),.dmemwe(we),
       .mtime(32'd0),.mem_stall(1'b0),.dbgdata(pc));
    always @(posedge ic) ir<=rom[ia[5:2]];
    always @(posedge rd) dout<=ram[da[3:2]];
    always @(posedge wr) if(!reset && we) begin
        if(op!==3'b010 || (stores==0 && (da!==0 || din!==18)) ||
           (stores==1 && (da!==12 || din!==324)) || stores>1)
            $fatal(1,"bad store %h %h",da,din);
        ram[da[3:2]]<=din;
        stores<=stores+1;
    end
    always @(posedge clk) if(!reset) begin
        n<=n+1;
        if(dut.raw_load_use) waits<=waits+1;
        if(dut.ex_m[3] && !dut.m_ready) mwait<=mwait+1;
        if(dut.IF_pcsrc && dut.EX_pc==28) branches<=branches+1;
        $display("C%02d IF=%02h ID=%02h EX=%02h load=%b mw=%b jump=%b store=%b WB=%d:%d",
            n+1,pc[7:0],dut.IF_ID[39:32],dut.EX_pc[7:0],dut.raw_load_use,
            dut.ex_m[3] && !dut.m_ready,dut.IF_pcsrc,we,
            dut.WB_regwr?dut.WB_rd:5'd0,dut.WB_regwr?dut.WB_wdata:32'd0);
    end
    initial begin
        for(i=0;i<16;i=i+1)rom[i]=32'h00000013;
        for(i=0;i<4;i=i+1)ram[i]=32'hdeadbeef;
        rom[0]=32'h00700093; // addi x1,x0,7
        rom[1]=32'h00208093; // addi x1,x1,2
        rom[2]=32'h00108133; // add  x2,x1,x1  -- MEM wins over WB
        rom[3]=32'h00202023; // sw   x2,0(x0)
        rom[4]=32'h00002183; // lw   x3,0(x0)
        rom[5]=32'h00218233; // add  x4,x3,x2  -- RAW on load
        rom[6]=32'h021202b3; // mul  x5,x4,x1
        rom[7]=32'h00528663; // beq  x5,x5,+12
        rom[8]=32'h00002223; // sw   x0,4(x0)  -- squash
        rom[9]=32'h00002423; // sw   x0,8(x0)  -- squash
        rom[10]=32'h00502623;// sw   x5,12(x0)
        rom[11]=32'h0000006f;// jal  x0,0
        repeat(4) @(negedge clk);reset=0;
        repeat(24) @(negedge clk);
        if(stores!=2 || waits!=1 || branches!=1 || mwait==0 ||
           ram[0]!==18 || ram[1]!==32'hdeadbeef || ram[2]!==32'hdeadbeef ||
           ram[3]!==324) $fatal(1,"retirement error");
        $display("PIPELINE PASS stores=%0d load=%0d mul_wait=%0d branch=%0d",stores,waits,mwait,branches);
        $finish;
    end
endmodule

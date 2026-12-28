`timescale 1ns/1ps
// AXI4 responder with independently stalled AW, W, AR, B and R channels.
module tb_store;
    reg ui=0,pixel=0,reset_ui=1,rst=1,calib=1;
    always #6.154 ui=~ui;
    always #12.5 pixel=~pixel;
    reg vs=0,valid=0,dim=0;
    reg [9:0] x=0,y=0;
    wire loaded,underrun,awvalid,wvalid,arvalid,bready,rready;
    wire [15:0] bg;
    wire [26:0] awaddr,araddr;
    wire [63:0] wdata;
    reg [63:0] rdata;
    reg bvalid=0,rvalid=0,rlast=0;
    reg [31:0] prng=32'hc51fa321;
    reg got_a=0,got_w=0,reading=0;
    wire awready=!got_a && prng[2];
    wire wready=!got_w && prng[1];
    wire arready=!reading && prng[0];
    reg [26:0] wa,ra;
    reg [63:0] wd;
    reg [63:0] memory[0:532479];
    wire [7:0] arlen;
    reg [7:0] length;
    reg cpu_wr=0;
    reg [2:0] cpu_index=3;
    reg [31:0] cpu_data;
    reg [1:0] bresp=0,rresp=0;
    wire [31:0] cpu_out;
    integer cw=0,cr=0,overlap=0;
    integer beat,writes=0,reads=0,n=0;
    frame_store dut(ui,reset_ui,calib,pixel,rst,valid,vs,dim,x,y,bg,loaded,underrun,
      awaddr,araddr,wdata,awvalid,wvalid,arvalid,bready,rready,
      awready,wready,bvalid,arready,rvalid,rlast,bresp,rresp,rdata,arlen,cpu_wr,cpu_index,cpu_data,cpu_out);
    always @(posedge ui) begin
        prng<={prng[30:0],prng[31]^prng[21]^prng[1]^prng[0]};
        if(awvalid && awready) begin wa<=awaddr; got_a<=1; end
        if(wvalid && wready) begin wd<=wdata; got_w<=1; end
        if(got_a && got_w && prng[4]) begin
            if(wa>=27'h400000) begin
                if(wa>=27'h410000 || wa[2:0]!=0 || !loaded) $fatal(1,"CPU range");
                cw<=cw+1;
            end else begin
            if(wa!==((writes/120000)*2097152+(writes%120000)/200*2048+(writes%200)*8))
                $fatal(1,"bad address %h write %d",wa,writes);
            writes<=writes+1;
            end
            if(^wd===1'bx) $fatal(1,"unknown data");
            memory[wa>>3]<=wd;
            got_a<=0; got_w<=0; bvalid<=1;
        end
        if(bvalid && bready) bvalid<=0;
        if(arvalid && arready) begin
            if(araddr>=27'h400000) begin
                if(araddr>=27'h410000 || arlen!==0 || araddr[2:0]!=0) $fatal(1,"CPU AR");
            end else if(arlen!==49) $fatal(1,"VGA burst");
            length<=arlen;
            if(araddr[11:0]+8*(arlen+1)>4096) $fatal(1,"burst crosses 4 KiB");
            ra<=araddr; reading<=1; beat<=0;
        end
        if(rvalid && rready) begin
            if(ra>=27'h400000) begin
                cr<=cr+1;
                if(valid) overlap<=overlap+1;
            end else reads<=reads+1;
            rvalid<=0;
            ra<=ra+8;
            beat<=beat+1;
            if(rlast) reading<=0;
        end else if(!rvalid && reading && prng[6]) begin
            rdata<=memory[ra>>3];
            rvalid<=1; rlast<=beat==length;
        end
    end
    wire [14:0] pos=y[9:2]*200+x[9:2];
    wire [63:0] ref_pixels;
    cover_rom golden(pixel,pos,x[1:0],y[1:0],dim,ref_pixels);
    always @(negedge pixel) if(valid) begin
        if(bg!==ref_pixels[15:0])
            $fatal(1,"pixel mismatch bank=%b x=%d y=%d bg=%h ref=%h",dim,x,y,bg,ref_pixels[15:0]);
        n=n+1;
    end
    task put(input [2:0] idx,input [31:0] val);
        begin
            @(negedge pixel); cpu_index=idx; cpu_data=val; cpu_wr=1;
            @(negedge pixel); cpu_wr=0;
        end
    endtask
    task command(input integer slot,input integer write_enable,input [63:0] value,input integer bad);
        integer guard;
        reg [63:0] result;
        begin
            put(0,slot); put(1,value[31:0]); put(2,value[63:32]); put(3,1+2*write_enable);
            #2; guard=0;
            if(!bad && cpu_out[0]!==1) $fatal(1,"missing BUSY");
            if(cpu_out[0]) begin
                // These writes during BUSY must be ignored.
                put(0,8191); put(3,3);
            end
            while(cpu_out[0] && guard<2000) begin @(negedge pixel); guard=guard+1; end
            if(cpu_out[1:0]!==2 || cpu_out[2]!==bad[0]) $fatal(1,"completion %x",cpu_out);
            cpu_index=4; #2; result[31:0]=cpu_out;
            cpu_index=5; #2; result[63:32]=cpu_out;
            if(!write_enable && !bad && result!==value) $fatal(1,"word %d %h vs %h",slot,result,value);
        end
    endtask
    integer seq;
    reg finished=0;
    initial begin
        wait(!rst); command(0,1,0,1);
        wait(loaded);
        command(8192,1,0,1); command(-1,0,0,1);
        bresp=2; command(8191,1,0,1); bresp=0;
        rresp=2; command(8191,0,0,1); rresp=0;
        wait(valid);
        for(seq=0;seq<8192;seq=seq+1)
            command(seq,1,{~seq,seq},0);
        for(seq=8191;seq>=0;seq=seq-1)
            command(seq,0,{~seq,seq},0);
        finished=1;
    end
    integer j,k,page;
    initial begin
        #200; rst=0; reset_ui=0;
        wait(loaded);
        if(writes!=240000) $fatal(1,"write count");
        $display("DDR LOAD PASS %d writes",writes);
        for(page=0;page<2;page=page+1) begin
            @(posedge pixel); dim<=page; vs<=1;
            repeat(4224) @(posedge pixel); vs<=0;
            repeat(2000) @(posedge pixel);
            for(j=0;j<600;j=j+1) begin
                for(k=0;k<800;k=k+1) begin
                    @(negedge pixel); #1; valid=1; y=j; x=k;
                end
                @(negedge pixel); #1; valid=0; x=0; y=0;
                repeat(255) @(negedge pixel);
            end
        end
        if(underrun || reads!=240000 || n!=960000) $fatal(1,"bad readback %d %d",reads,n);
        if(!finished || cw!=8193 || cr!=8193 || overlap<1) $fatal(1,"CPU counts %d %d",cw,cr);
        $display("SHARED PASS all 8192 slots, %0d reads in active video, busy/range/BRESP/RRESP checked",overlap);
        $display("DDR PASS writes=%d reads=%d pixels=%d",writes,reads,n);
        $finish;
    end
    initial #100000000 $fatal(1,"DDR timeout");
endmodule

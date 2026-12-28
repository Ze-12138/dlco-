// Drive a real 1056 x 628 frame interval. No skipped time or shortened timer.
// Fixed CPU workload and injected FIFO/key levels are test inputs.
`timescale 1ns/1ps
module tb_play_stats;
    localparam FRAME=663168, LEAD=120000, WORK=20000;
    reg clk=0,rst=1,vs=0,start=0,running=0,paused=0,pending=0,wr=0;
    reg [10:0] addr=68;
    reg [31:0] data=0,song_ms=0,key_age=0;
    reg [13:0] level=8192;
    reg pcm_on=1,pop=0,video_fault=0,key_pop=0;
    wire [31:0] result;
    play_stats dut(.*);
    always #12.5 clk=~clk;
    integer frame,f,i,before_ms,max_old=0,min_old=100,max_age=0;
    task scene;
        begin
            addr=1; wr=1; data=0; @(negedge clk);
            addr=4; data=1; @(negedge clk);
            wr=0; repeat(WORK-1) @(negedge clk);
            wr=1; addr=0; @(negedge clk);
            wr=0; addr=68; pending=1;
        end
    endtask
    task boundary;
        begin
            vs=1; @(negedge clk); vs=0; pending=0;
        end
    endtask
    initial begin
        repeat(3) @(negedge clk); rst=0; start=1; @(negedge clk);
        start=0; running=1;
        for(frame=1;frame<=60;frame=frame+1) begin
            before_ms=song_ms;
            if(frame>1) begin
                if(result!==1) $fatal(1,"gate did not close");
                repeat(FRAME-LEAD-1) @(negedge clk);
                if(result!==1) $fatal(1,"early gate");
                @(negedge clk);
                if(result!==0) $fatal(1,"late gate");
                song_ms=(frame*FRAME-LEAD)/40000;
            end
            scene();
            if(frame==1) repeat(FRAME-LEAD) @(negedge clk);
            repeat(LEAD-WORK-3) @(negedge clk);
            song_ms=frame*FRAME/40000;
            level=8192-frame*8;
            key_pop=1; key_age=frame%3;
            boundary();
            key_pop=0;
            if(frame>1) begin
                if(song_ms-before_ms>max_old) max_old=song_ms-before_ms;
                if(song_ms-before_ms<min_old) min_old=song_ms-before_ms;
                if(dut.age!==3) $fatal(1,"age %d",dut.age);
                if(dut.age>max_age) max_age=dut.age;
            end
        end
        repeat(40000000-60*FRAME) @(negedge clk);
        if(dut.fps!==60 || dut.missed!==0 || dut.peak!==WORK) $fatal(1,"fps/peak");
        f=$fopen("counters.hex","w");
        for(i=64;i<=69;i=i+1) begin
            addr=i; #1; $fdisplay(f,"%08x",result);
        end
        $fclose(f);
        $display("CADENCE PASS 40000000 clocks, 60 commits, 0 missed, first immediate, 59 late, early age %0d..%0d ms, late %0d ms, injected work %0d cycles",min_old,max_old,max_age,dut.peak);
        addr=68; level=0; pop=1; video_fault=1;
        boundary(); pop=0;
        if(dut.missed!==1 || dut.low!==16'h8000 || dut.empty_count!==1 || dut.queue_peak!==2)
            $fatal(1,"miss / low / starvation / queue");
        addr=69; #1; if(!result[16]) $fatal(1,"fault");
        paused=1; @(negedge clk); addr=68; #1;
        if(result!==0) $fatal(1,"pause gate");
        boundary(); if(dut.missed!==1) $fatal(1,"pause counted");
        paused=0; start=1; @(negedge clk); start=0;
        if(dut.missed!==0 || dut.low!==0 || dut.queue_peak!==0 || dut.peak!==0 || dut.fps!==0)
            $fatal(1,"reset");
        $display("STATS PASS missed, low water, empty read, queue, video fault, pause and restart");
        $finish;
    end
endmodule

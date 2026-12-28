`timescale 1ns/1ps
module tb_burst_lights;
    reg clk=0, rst=1, commit=0, enable=1, run=1, paused=0, start=0;
    reg [1:0] page=2'd1, quality=2'd2;
    reg [31:0] ms=0, fw0=0, fw1=0, fw2=0;
    wire [15:0] lamps;
    wire [3:0] level;
    wire [23:0] rgb;
    wire [7:0] count;
    always #5 clk=~clk;
    burst_lights dut(.clk(clk),.rst(rst),.commit(commit),.page(page),.quality(quality),
        .enable(enable),.run(run),.paused(paused),.start(start),.ms(ms),
        .fw0(fw0),.fw1(fw1),.fw2(fw2),.lamps(lamps),.level(level),.rgb(rgb),.count(count));
    task pulse_commit;
        begin
            @(negedge clk); commit=1;
            @(negedge clk); commit=0;
            @(posedge clk); @(posedge clk); #1;
        end
    endtask
    integer cnt_before;
    initial begin
        repeat(3) @(negedge clk); rst=0;
        ms=100;
        fw0=32'h8000_0000; fw1=0; fw2=0;
        pulse_commit();
        if (lamps[12] !== 1'b1 || level == 0) $fatal(1,"fresh left no burst");
        cnt_before=count;
        fw0=32'h8000_0001; ms=101;
        pulse_commit();
        if (count != cnt_before) $fatal(1,"increasing age retriggered");
        if (lamps[12] !== 1'b1) $fatal(1,"burst ended too early");
        // Valid drops, then returns at age 0: this is a new shell.
        fw0=0; ms=110; pulse_commit();
        fw0=32'h8000_0000; ms=111; pulse_commit();
        if (count != cnt_before + 1) $fatal(1,"rearm failed count=%0d", count);
        // Two shells in the same commit must each count.
        cnt_before=count;
        fw1=32'h8000_0000; fw2=32'h8000_0002; ms=300;
        pulse_commit();
        if (count != cnt_before + 2) $fatal(1,"two events counted %0d", count - cnt_before);
        if (lamps[8] !== 1'b1 || lamps[3] !== 1'b1) $fatal(1,"two-light merge failed");
        // Pause clears and freezes residual.
        paused=1; @(posedge clk); #1;
        if (lamps !== 16'd0) $fatal(1,"pause did not clear");
        paused=0; ms=500; fw1=0; fw2=0; fw0=32'h8000_0000; pulse_commit();
        // After pause, a valid transition 1->0->1 with the same age must rearm.
        if (count != cnt_before + 2 || lamps!=0) $fatal(1,"stale shell replayed on resume");
        fw0=32'h8000_004d; ms=600; pulse_commit();
        fw0=32'h8001_0000; ms=625; pulse_commit();
        if (count != cnt_before+3 || rgb!==24'h6df000) $fatal(1,"age rollover / palette");
        fw0=0; fw2=32'h8002_0001; ms=641; pulse_commit();
        if (rgb!==24'h6dff8b) $fatal(1,"left/right mixed palette");
        fw2=0; ms=1000; pulse_commit();
        fw1=32'h8004_0000; pulse_commit();
        if (rgb!==24'hfc6fc6) $fatal(1,"center palette");
        ms=1299; pulse_commit(); if(!level) $fatal(1,"grand shell too short");
        ms=1301; pulse_commit(); if(level) $fatal(1,"grand shell too long");
        // Switching enable off clears active and suppresses new events.
        enable=0; @(posedge clk); #1;
        if (lamps !== 16'd0) $fatal(1,"disable did not clear");
        cnt_before=count;
        fw0=0; ms=600; pulse_commit();
        fw0=32'h8000_0000; ms=601; pulse_commit();
        if (count != cnt_before) $fatal(1,"disabled mode counted");
        $display("BURST PASS count=%0d", count);
        $finish;
    end
endmodule

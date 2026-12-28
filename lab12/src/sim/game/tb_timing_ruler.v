`timescale 1ns/1ps
module tb_timing_ruler;
    reg clk=0, rst=1, strobe=0, enable=1, start=0, run=1, paused=0;
    reg [9:0] delta=0;
    reg [31:0] ms=1000;
    wire [15:0] lamps;
    wire [3:0] level;
    timing_ruler dut(.clk(clk),.rst(rst),.strobe(strobe),.delta(delta),
        .enable(enable),.start(start),.run(run),.paused(paused),.ms(ms),
        .lamps(lamps),.level(level));
    always #12.5 clk=~clk;
    task check(input [9:0] d, input [15:0] exp, input [127:0] label);
        begin
            rst=1; @(posedge clk); #1; rst=0; ms=1000;
            @(posedge clk); #1;
            delta=d; strobe=1; @(posedge clk); #1; strobe=0;
            if (lamps!==exp) begin
                $display("FAIL %0s lamps=%h expected=%h",label,lamps,exp);
                $fatal;
            end
        end
    endtask
    integer k;
    initial begin
        check(1024-180, 16'h8000, "early180");
        check(1024-16,  16'h0200, "early16");
        check(1024-15,  16'h0180, "early15");
        check(0,        16'h0180, "center0");
        check(15,       16'h0180, "late15");
        check(16,       16'h0040, "late16");
        check(180,      16'h0001, "late180");
        // merge window: larger absolute error wins
        rst=1; @(posedge clk); #1; rst=0; ms=2000; @(posedge clk); #1;
        delta=16; strobe=1; @(posedge clk); #1; strobe=0;
        ms=2001; @(posedge clk); #1;
        delta=1024-30; strobe=1; @(posedge clk); #1; strobe=0;
        if (lamps!==16'h0200) begin $display("FAIL merge %h",lamps); $fatal; end
        // pause / restart clears
        paused=1; @(posedge clk); #1;
        if (lamps!==16'h0000 || level!==4'd0) begin $display("FAIL pause"); $fatal; end
        paused=0;
        // fade and expiry
        ms=3000; @(posedge clk); #1; delta=0; strobe=1; @(posedge clk); #1; strobe=0;
        for (k=0;k<130;k=k+1) begin ms=3000+k+1; @(posedge clk); #1; end
        if (level==4'd15) begin $display("FAIL fade level=%d",level); $fatal; end
        for (k=0;k<80;k=k+1) begin ms=3131+k; @(posedge clk); #1; end
        if (lamps!==16'h0000) begin $display("FAIL expiry %h",lamps); $fatal; end
        $display("TIMING RULER PASS");
        $finish;
    end
endmodule

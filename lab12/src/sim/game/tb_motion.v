`timescale 1ns/1ps
module tb_motion;
    reg clk=0, rst=1, enable=1, valid=1, timeout=0, sample_valid=0;
    reg signed [15:0] sx=0, sy=0, sz=0;
    reg [31:0] ms=0;
    wire signed [7:0] ox, oy;
    wire trigger, calibrated, armed;
    wire [7:0] count;
    always #5 clk=~clk;
    motion_filter dut(.clk(clk),.rst(rst),.enable(enable),.valid(valid),.timeout(timeout),
        .sample_valid(sample_valid),.sample_x(sx),.sample_y(sy),.sample_z(sz),.ms(ms),
        .offset_x(ox),.offset_y(oy),.trigger(trigger),.trigger_count(count),
        .calibrated(calibrated),.armed(armed));
    task send(input signed [15:0] x, input signed [15:0] y, input signed [15:0] z);
        begin
            @(negedge clk); sx=x; sy=y; sz=z; sample_valid=1; ms=ms+10;
            @(negedge clk); sample_valid=0;
        end
    endtask
    integer i, tcount;
    initial begin
        repeat(3) @(negedge clk); rst=0;
        for (i=0;i<64;i=i+1) send(16'sd100,16'sd200,16'sd300);
        @(negedge clk);
        if (!calibrated) $fatal(1,"not calibrated");
        if (ox !== 0 || oy !== 0) $fatal(1,"offsets not zero at rest");
        tcount=count;
        // Two hard shocks within five samples trigger once.
        send(16'sd600,16'sd200,16'sd300);
        if (count !== tcount) $fatal(1,"triggered too early");
        send(16'sd600,16'sd200,16'sd300);
        @(negedge clk);
        if (count !== tcount+1) $fatal(1,"shock did not trigger");
        // Still inside cooldown: a second shock must not retrigger.
        send(16'sd600,16'sd200,16'sd300);
        send(16'sd600,16'sd200,16'sd300);
        if (count !== tcount+1) $fatal(1,"cooldown failed");
        // Large sustained tilt saturates the offsets.
        for (i=0;i<100;i=i+1) send(16'sd700,16'sd200,16'sd300);
        @(negedge clk);
        if (ox !== 12 || oy !== 0) $fatal(1,"offset did not saturate");
        for(i=0;i<200;i=i+1) send(100,200,300);
        if(!armed) $fatal(1,"did not rearm");
        timeout=1; @(negedge clk); timeout=0;
        if(calibrated || ox || oy) $fatal(1,"stale sensor");
        for(i=0;i<64;i=i+1) send(100,200,300);
        tcount=count;
        for(i=0;i<6000;i=i+1) send(100+(i%3),200,300);
        if(count!=tcount || !calibrated || ox || oy) $fatal(1,"static drift");
        for(i=0;i<100;i=i+1) send(100-i*5,200-i*5,300);
        if(count!=tcount || ox!==-12 || oy!==-6) $fatal(1,"negative slow tilt");
        // Disabling clears calibration and outputs.
        enable=0; @(negedge clk);
        if (calibrated || ox !== 0 || oy !== 0) $fatal(1,"disable clear failed");
        $display("MOTION PASS count=%0d ox=%0d oy=%0d",count,ox,oy);
        $finish;
    end
endmodule

`timescale 1ns/1ps
module tb_cal_click;
    reg clk=0,rst=1,start=0,stop=0,mode=0,audio_run=0,audio_paused=0;
    reg [31:0] ms=100;
    wire [31:0] t0,state;
    wire tone, pwm;
    cal_click dut(.clk(clk),.rst(rst),.ms(ms),.start(start),.stop(stop),
        .mode(mode),.audio_run(audio_run),.audio_paused(audio_paused),
        .t0(t0),.state(state),.cal_tone_active(tone),.cal_pwm(pwm));
    always #12.5 clk=~clk;
    integer k, beats, last_start;
    reg [7:0] prev_sent;
    initial begin
        repeat(3) @(negedge clk); rst=0;
        @(negedge clk); start=1; @(negedge clk); start=0;
        if (t0!==32'd1100) begin $display("FAIL t0=%d",t0); $fatal; end
        if (!state[0]) begin $display("FAIL busy"); $fatal; end
        beats=0; last_start=0; prev_sent=0;
        for(k=0;k<14000;k=k+1) begin
            @(negedge clk); ms=ms+1; #1;
            if (state[15:8] != prev_sent) begin
                beats=beats+1;
                if (last_start!=0 && (ms-last_start)!=625) begin
                    $display("FAIL spacing %0d at %0d",ms-last_start,beats); $fatal;
                end
                last_start=ms;
                prev_sent=state[15:8];
            end
        end
        if (beats!=20) begin $display("FAIL beats=%0d",beats); $fatal; end
        if (state[15:8]!=8'd20 || state[1]!==1'b1) begin
            $display("FAIL state=%h",state); $fatal;
        end
        // reject when music is running
        ms=20000; audio_run=1; start=1; @(negedge clk); start=0;
        if (!state[2] || state[0]) begin $display("FAIL reject state=%h",state); $fatal; end
        audio_run=0;
        // stop clears
        start=1; @(negedge clk); start=0;
        stop=1; @(negedge clk); stop=0;
        if (state[0] || tone) begin $display("FAIL stop"); $fatal; end
        ms=32'hfffffe00; start=1; @(negedge clk); start=0;
        if(t0!==488) $fatal(1,"wraparound");
        ms=487; @(negedge clk); if(tone) $fatal(1,"early");
        ms=488; @(negedge clk); if(!tone) $fatal(1,"missing click");
        mode=1; @(negedge clk); if(tone || state[0]) $fatal(1,"mode did not stop calibration");
        $display("CAL CLICK PASS");
        $finish;
    end
endmodule

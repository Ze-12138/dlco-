`timescale 1ns/1ps
module clk_gen(input clk_in,output reg clk40=0,output clk200,locked); always #12.5 clk40=~clk40; assign locked=1; assign clk200=clk_in; endmodule
module tb_system;
    reg clk=0,resetn=0,psclk=1,psdat=1;
    always #5 clk=~clk;
    // Short raster below has only nine lines. Match the frame gate to
    // that fixture; tb_play_stats checks the real frame period independently.
    defparam dut.perf.FRAME=9504, dut.perf.LEAD=9504;
    lab12_top dut(.clk_100m(clk),.cpu_resetn(resetn),.SW(16'b0),.btnc(1'b0),
                  .PS2_CLK(psclk),.PS2_DAT(psdat));
    task send;
        input [7:0] code;
        reg [10:0] word;
        integer i;
        begin
            word={1'b1,~^code,code,1'b0};
            for(i=0;i<11;i=i+1) begin
                psdat=word[i]; #400; psclk=0; #800; psclk=1; #400;
            end
        end
    endtask
    reg [8*16-1:0] tty=0;
    integer prompts=0, mcount=0, committed=0;
    reg display_bench=0;
    integer trace;
    always @(posedge dut.clk40)
        if(display_bench && dut.gfx_sel && dut.dmemwe)
            $fdisplay(trace,"%04h %08h",dut.dmemaddr[12:0],dut.dmemdatain);
    always @(posedge dut.clk40) begin
        if(dut.u_cpu.ex_m[3] && dut.u_cpu.m_ready) mcount<=mcount+1;
        if(display_bench && dut.gfx_sel && dut.dmemwe && dut.dmemaddr[12:0]==0)
            committed<=committed+1;
    end
    always @(posedge dut.clk40)
        if(dut.io_sel && dut.dmemwe && dut.dmemaddr[3:0]==12'hc) begin
            tty<={tty[119:0],dut.dmemdatain[7:0]};
`ifdef SHARED_SIM
            $write("%c",dut.dmemdatain[7:0]);
`endif
            if(display_bench) $write("%c",dut.dmemdatain[7:0]);
            if(dut.dmemdatain[7:0]==62) prompts<=prompts+1;
        end
    task serial_byte;
        input [7:0] expected;
        reg [7:0] got;
        integer b;
        begin
            @(negedge dut.uart_txd);
            repeat(173) @(posedge dut.clk40);
            for(b=0;b<8;b=b+1) begin
                repeat(347) @(posedge dut.clk40);
                got[b]=dut.uart_txd;
            end
            if(got!==expected) $fatal(1,"UART expected %h received %h",expected,got);
        end
    endtask
    reg tx_pass=0;
    integer irqs=0,returns=0;
    always @(posedge dut.clk40) begin
        if(dut.u_cpu.trap_take) irqs<=irqs+1;
        if(dut.u_cpu.mret_take) returns<=returns+1;
    end
    task bench;
        begin
            trace=$fopen("bench.trace","w");
            if(!trace) $fatal(1,"trace open");
            display_bench=1;
            send('h32);send('h24);send('h31);send('h21);send('h33);send('h5a);
            wait(tty[79:0]=="bench done");
            if(committed!=3) $fatal(1,"bench commits %d",committed);
            $fclose(trace);
            if($test$plusargs("base") ? mcount!=0 : mcount<10) $fatal(1,"wrong ISA");
            $writememh("terminal.hex",dut.u_text.u_text_mem.mem);
            $display("\nBENCH PASS retired M ops %d",mcount);
        end
    endtask
    // Exercise real keyboard decoding, terminal output, RV32 firmware,
    // calibration MMIO, and the muted-hit ruler together. Fast-forward only
    // the idle gap between beats; all PS/2 bytes still traverse the FIFO.
    task encore;
        integer beat_no;
        begin
            force dut.SW=16'h3800;
            send('h76); send('hf0); send('h76); wait(prompts==1);
            send('h42); send('h24); send('h35); send('h1b); send('h5a);
            wait(tty[63:0]=="KEY TEST");
            send('h23); send('h23); send('h2b);
            repeat(60000) @(negedge dut.clk40);
            dut.ms=dut.ms+60;
            wait(tty[55:0]=="PEAK: 2");
            wait(tty[79:0]=="PRESSES: 2");
            $display("KEYS SOC PASS D repeat + F");
            send('hf0); send('h23); send('hf0); send('h2b);
            send('h76); send('hf0); send('h76); wait(prompts==2);
            send('h21); send('h1c); send('h4b); send('h5a);
            wait(dut.cal_state[0]); repeat(2000) @(negedge dut.clk40);
            for(beat_no=0;beat_no<20;beat_no=beat_no+1)begin
                @(negedge dut.clk40); dut.ms=dut.cal_t0+625*beat_no;
                repeat(10) @(negedge dut.clk40);
                if(dut.cal_state[15:8]!==beat_no+1) $fatal(1,"beat index");
                dut.ms=dut.ms+50;
                if(beat_no>=4)begin send('h2b); send('hf0); send('h2b); end
                repeat(9500) @(negedge dut.clk40);
            end
            dut.ms=dut.cal_t0+19*625+250;
            wait(tty[103:0]=="SUGGEST 50 MS");
            send('h5a);
            wait(tty[95:0]=="SET TO 50 MS");
            $display("CAL SOC PASS 16 F taps, +50 ms applied");
            repeat(500) @(negedge dut.clk40); dut.ms=dut.ms+800;
            wait(prompts==3);
            send('h34); send('h1c); send('h3a); send('h24); send('h5a);
            wait(dut.mode); send('h25); send('h42); send('h29);
            wait(dut.audio_run && dut.u_stage.live[4]==1);
            @(negedge dut.clk40);
            dut.ms=dut.ms+2800-dut.u_audio.song_ms;
            dut.u_audio.song_ms=2800;
            send('h2b); send('hf0); send('h2b);
            wait(dut.debug_reg==8403); repeat(12) @(negedge dut.clk40);
            if(dut.ruler_lamps!==16'h0180 || dut.u_concert.flash[1]!==0)
                $fatal(1,"muted F / corrected offset ruler");
            $display("ENCORE SOC PASS corrected P4, SW11/12/13, muted ruler, 8403");
            $finish;
        end
    endtask
    initial begin
        wait(resetn);
        if($test$plusargs("encore")) begin
            serial_byte(8'h53); serial_byte(8'h34);
        end else if($test$plusargs("practice")) begin
            serial_byte(8'h34); serial_byte(8'h53);
            serial_byte(8'h34); serial_byte(8'h53);
            serial_byte(8'h50);
        end else if(!$test$plusargs("irq")) serial_byte(8'h50);
        serial_byte(8'h53); tx_pass=1;
    end
`ifdef SHARED_SIM
    // Skip the 240000 startup stores in this CPU test only. tb_store checks
    // both the full load and the full raster without this shortcut.
    initial begin
        wait(resetn); @(negedge dut.ui_clk);
        dut.frames.state=4; dut.frames.filled=1;
    end
    reg saw_ddr=0,saw_run=0,saw_avg=0,saw_easy=0;
    always @(posedge dut.clk40) begin
        if(tty[71:0]=="DDR2 PASS") saw_ddr<=1;
        if(tty[103:0]==($test$plusargs("easy")?"score 0002841":"score 0002736")) saw_run<=1;
        if(tty=="EZ 4 / 352 notes") saw_easy<=1;
        if(tty[55:0]=="AVG(ms)") saw_avg<=1;
    end
`endif
    // Shorten blanking intervals for CPU smoke testing only.
    always @(negedge dut.clk40)
        if (!dut.rst && dut.u_vga.y_cnt==10'd8) dut.u_vga.y_cnt=627;
    initial begin
        #400; resetn=1;
        wait(dut.mode===1 && dut.u_stage.ready===1);
        $display("TITLE at ms=%d",dut.ms);
        if($test$plusargs("encore")) encore();
        if($test$plusargs("practice")) begin
            send('h25); send('hf0); send('h25); // select P4
            send('h29); send('hf0); send('h29);
            wait(dut.audio_run===1); @(negedge dut.clk40);
            if(dut.u_audio.step!==499 || dut.u_audio.step_cnt!==3000)
                $fatal(1,"wrong practice audio cue");
            wait(dut.u_stage.live[4]==1);
            @(negedge dut.clk40);
            dut.ms=dut.ms+2750-dut.u_audio.song_ms;
            dut.u_audio.song_ms=2750;
            send('h2b); send('hf0); send('h2b); // F at 158750
            wait(dut.debug_reg==8403);
            wait(dut.u_stage.live[5]>=95);
            repeat(55) @(negedge dut.clk40);
            if(dut.u_concert.base!==6240 || dut.u_concert.tick!==(156000+dut.audio_song_ms)/25 ||
               dut.u_concert.flash[1]===0 || ^dut.u_concert.flash[1]===1'bx ||
               dut.panel_digits!==32'h00008403 || !dut.u_concert.live[4])
                $fatal(1,"P4 lights, strike or decimal score lost synchronization");
            $display("P4 LIGHTS PASS at cue %d, F accent %d",dut.u_concert.tick,dut.u_concert.flash[1]);
            if(!dut.u_stage.live[11][31] || dut.u_stage.live[5]>98)
                $fatal(1,"practice scene not aligned");
            $display("P4 first F scored %d, dual surface, progress %d",dut.debug_reg,dut.u_stage.live[5]);
            send('h0d); wait(!dut.audio_run); wait(dut.audio_run);
            @(negedge dut.clk40);
            if(dut.u_audio.step!==499 || dut.u_audio.step_cnt!==3000)
                $fatal(1,"retry failed to seek");
            repeat(9) @(negedge dut.clk40);
            if(dut.u_concert.tick!==6240 || dut.u_concert.flash[1]!==0)
                $fatal(1,"P4 retry retained old lighting");
            send('h0d); send('hf0); send('h0d); // keyboard repeat
            wait(dut.debug_reg==0);
            @(negedge dut.clk40);
            dut.ms=dut.ms+23560-dut.u_audio.song_ms;
            dut.u_audio.song_ms=23560;
            wait(dut.u_stage.live[4]==3);
`ifdef SHARED_SIM
            if(dut.u_mig.stores!=0) $fatal(1,"practice overwrote DDR history");
`endif
            send('h32); send('hf0); send('h32); wait(dut.u_stage.live[4]==0);
            send('h32); send('hf0); send('h32); send('h29);
            wait(dut.audio_run); @(negedge dut.clk40);
            if(dut.u_audio.step!==0 || dut.u_audio.step_cnt!==0)
                $fatal(1,"B did not restore full song");
            repeat(9) @(negedge dut.clk40);
            if(dut.u_concert.tick!==0 || dut.u_concert.base!==0)
                $fatal(1,"B did not restore full light track");
            send('h76); wait(tx_pass && !dut.mode && !dut.audio_run);
            $display("PRACTICE SOC PASS PS/2 P4 F, TAB, repeat, result, B, full song, UART 4S4SPS");
            $finish;
        end
        if($test$plusargs("irq")) begin
            send('h76); wait(prompts==1);
            send('h21);send('h1b);send('h2d);send('h2c);send('h24);send('h1b);send('h2c);send('h5a);
            wait(tty[95:0]=="csr: traps=3");
            wait(prompts==2);
            if(irqs!=3 || returns!=3 || dut.u_cpu.csr_mstatus[3]!==0 ||
               dut.u_cpu.csr_mcause!==32'h80000007 || !tx_pass)
                $fatal(1,"timer trap/return mismatch");
            $display("IRQ PASS csrtest: 3 timer interrupts, 3 MRET, mcause=%h, ms=%d",
                     dut.u_cpu.csr_mcause,dut.ms);
            $finish;
        end
        if($test$plusargs("easy"))begin
            send('h4b); send('hf0); send('h4b);
        end
        @(negedge dut.clk40); dut.ms=60000; // exercise the song epoch correction
        send(8'h29); send(8'hf0); send(8'h29);
        wait(dut.audio_run===1);
        wait(dut.u_stage.live[4]==1);
        $display("PLAY at ms=%d",dut.ms);
        // Jump both timers together to the opening chord at 10625 ms.
        @(negedge dut.clk40);
        dut.ms=dut.ms+10625-dut.u_audio.song_ms;
        dut.u_audio.song_ms=10625;
        if($test$plusargs("easy"))begin
            send(8'h34);
            wait(dut.debug_reg==2841);
            $display("EZ 4 first G score=%d",dut.debug_reg);
        end else begin
            send(8'h23); send(8'h34);
            wait(dut.debug_reg==2736);
            $display("OPENING CHORD score=%d",dut.debug_reg);
        end
`ifdef SHARED_SIM
        @(negedge dut.clk40); dut.u_audio.song_ms=199380;
        wait(dut.u_stage.live[4]==3);
        if(dut.u_mig.stores!=733) $fatal(1,"record not saved");
`endif
        send(8'h76);
        wait(dut.mode===0 && dut.audio_run===0);
        wait(tx_pass);
        wait(prompts==1);
`ifdef SHARED_SIM
        send('h23);send('h23);send('h2d);send('h2c);send('h24);send('h1b);send('h2c);send('h5a);
        wait(prompts==2);
        send('h2d);send('h24);send('h2a);send('h43);send('h24);send('h1d);send('h5a);
        wait(prompts==3);
        if(!saw_ddr || !saw_run || !saw_avg || dut.underrun || !dut.u_mig.bursts ||
           dut.u_mig.loads!=765 || dut.u_mig.stores!=765)
            $fatal(1,"bad DDR report %b%b%b %d %d",saw_ddr,saw_run,saw_avg,dut.u_mig.loads,dut.u_mig.stores);
        if($test$plusargs("easy"))begin
            if(!saw_easy) $fatal(1,"missing EZ 4 history label");
            $writememh("easy_review.hex",dut.u_text.u_text_mem.mem);
        end else $writememh("review.hex",dut.u_text.u_text_mem.mem);
        $display("DDR SOC PASS PS/2 ddrtest + review, 765 writes, 765 reads, %0d VGA bursts",dut.u_mig.bursts);
        $finish;
`endif
        send(8'h33); send(8'h24); send(8'h4b); send(8'h4b); send(8'h44); send(8'h5a);
        wait(tty[95:0]=="Hello World!");
        wait(prompts==2);
        send(8'h2b); send(8'h43); send(8'h32); send(8'h29); send(8'h16); send(8'h45); send(8'h5a);
        wait(tty[95:0]=="fib(10) = 55");
        wait(prompts==3);
        send(8'h2c); send(8'h43); send(8'h3a); send(8'h24); send(8'h5a);
        wait(tty[87:0]=="The time is");
        wait(prompts==4);
        send('h22); send('h35); send('h2c); send('h66); send('h1a); send('h5a);
        wait(tty[119:0]=="Unknown Command");
        wait(prompts==5);
        // Shift-9, 9, Shift-=, 6, Shift-8, 6, Shift-0, minus, 3
        send('h12);send('h46);send('hf0);send('h12);send('h46);
        send('h12);send('h55);send('hf0);send('h12);send('h36);
        send('h12);send('h3e);send('hf0);send('h12);send('h36);
        send('h12);send('h45);send('hf0);send('h12);send('h4e);send('h26);send('h5a);
        wait(tty[31:0]=="= 42");
        wait(prompts==6);
        send('h16);send('h4a);send('h45);send('h5a);
        wait(tty=="division by zero");
        wait(prompts==7);
        $display("SYSTEM PASS PS2 + UART P/S + hello, fib, time, backspace, unknown, expression, div0");
        bench();
        if($test$plusargs("scroll")) begin
            display_bench=0;
            wait(prompts==8);
            send('h1c);send('h22);send('h43);send('h2c);send('h24);send('h1b);send('h2c);send('h5a);
            wait(tty[103:0]=="cafebabe r3=0");
            wait(prompts==9);
            send('h33);send('h24);send('h4b);send('h4d);send('h5a);
            wait(tty[23:0]=="\n> ");
            @(negedge dut.clk40);
            if(dut.cursor_reg[11:7]!=29 || dut.u_text.u_text_mem.mem[29*70]!==8'h3e ||
               dut.u_text.u_text_mem.mem[28*70+2]!==8'h55 ||
               dut.u_text.u_text_mem.mem[27*70+2]!==8'h68)
                $fatal(1,"scroll failure %h",dut.cursor_reg);
            $display("SCROLL PASS AXI readback, help output, bottom rows in character RAM");
            $writememh("scrolled.hex",dut.u_text.u_text_mem.mem);
        end
        $finish;
    end
    initial begin
        #80000000;
        $fatal(1,"timeout PC=%h mode=%b ms=%d score=%d tty=%s",dut.imemaddr,dut.mode,dut.ms,dut.debug_reg,tty);
    end
endmodule


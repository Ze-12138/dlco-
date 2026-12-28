// Compile as SystemVerilog (Vivado File Type: SystemVerilog, or iverilog -g2012).
// Run a real SPI loop including CRC, fragmented FAT chains and real media.
`timescale 1ns/1ps
module media_test;
 reg clk=0,rst=1,video=0,shortsong=0,pause_req=0,frame=0,corrupt=0,nocard=0;
 always #2 clk=~clk;
 wire cs,sck,mosi,miso,pwm,shown,paused,ended,waiting;
 wire [2:0] err;wire [15:0] elapsed,total;wire [7:0] vol;wire [11:0] color;
 reg [10:0] x=0;reg [9:0] y=0;
 playback #(.POWER(3),.STARTDIV(3)) u(clk,rst,1'b1,video,shortsong,pause_req,frame,nocard?1'b1:miso,
   x,y,cs,sck,mosi,pwm,err,shown,paused,ended,waiting,color,elapsed,total,vol);
 sd_card model(sck,cs,mosi,corrupt,miso);
 reg [15:0] golden[0:4095];
 integer i,count=0,j,wordno,frames=0;
 task automatic reset;begin rst=1;repeat(8)@(negedge clk);rst=0;end endtask
 task automatic require_ok;begin
   if(err!==0)$fatal(1,"err %0d lba %d host %d fs %d",err,u.lba,u.card.st,u.fs.state);
 end endtask
 initial begin
   repeat(13000000)@(posedge clk);$fatal(1,"timeout %d %d %d",u.lba,u.fs.state,u.card.st);
 end
 always @(posedge clk)if(!rst&&video&&u.play_ok&&u.sample_tick)begin
   if(u.sample_q!==golden[count])$fatal(1,"movie sample %d",count);
   count=count+1;
 end
 initial begin
   nocard=1;reset();wait(err!=0);if(err!=1)$fatal(1,"no SD");nocard=0;
   corrupt=1;reset();wait(err!=0);if(err!=4||shown)$fatal(1,"bad CRC");corrupt=0;
   $display("PASS missing SDHC and corrupt sector");$fflush();
   for(j=0;j<2;j=j+1)begin
     shortsong=j;pause_req=1;
     if(j==0)$readmemh("samples0.hex",golden);else $readmemh("samples1.hex",golden);
     reset();wait(u.fill==4||err!=0);require_ok();
     for(i=0;i<4096;i=i+1)if(u.samples[i]!==golden[i])$fatal(1,"music %d",i);
     if(!paused||u.played!=0)$fatal(1,"pause");
     pause_req=0;repeat(30941)@(negedge clk);
     if(u.played!=10)$fatal(1,"bad sample rate %d",u.played);
     $display("PASS track %d 4096 samples, fragmented FAT, pause, 24 kHz",j);$fflush();
   end
   video=1;shortsong=0;
   $readmemh("samples2.hex",golden,0,1599);
   reset();wait(u.complete||err!=0);require_ok();@(negedge clk);
   if(u.fill!=2||u.complete!==1)$fatal(1,"incomplete");
   $display("PASS HSV2 video packets buffered");$fflush();
   frame=1;@(negedge clk);frame=0;
   repeat(1237499)@(negedge clk);
   frame=1;@(negedge clk);frame=0;
   repeat(3)begin
     repeat(1237499)@(negedge clk);frame=1;@(negedge clk);frame=0;
   end
   if(!ended||count!=1600||shown)$fatal(1,"duration mismatch %d shown %b",count,shown);
   $display("PASS two frames 1600 exact samples, EOF and VGA cadence");
   $finish;
 end
endmodule

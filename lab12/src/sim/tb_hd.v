// HDL regression: +VIDEO=path_to_WALK.HSV. Needs cosines.mem and chroma.mem.
// Test frame 270 on a 1650x750 scan. Capture only the active window.
`timescale 1ns/1ps
module tb_hd;
 reg clk=0,rst=1,frame=0,shown=0,wr=0;
 reg [10:0] x=0; reg [9:0] y=0;
 reg [15:0] addr;reg [7:0] data;wire [11:0] color;
 reg [2047:0] path;
 video_hd d(clk,rst,frame,shown,x,y,wr,2'd0,addr,data,2'd0,color);
 always #5 clk=~clk;
 integer f,h,v,i,n,z,fd;
 initial begin
   if(!$value$plusargs("VIDEO=%s",path))path="WALK.HSV";
   f=$fopen(path,"rb");if(!f)$fatal(1,"Missing video");
   if($fseek(f,512+43008*270,0))$fatal(1,"seek");
   repeat(5)@(negedge clk);
   wr=1;
   for(i=0;i<40960;i=i+1) begin
     n=$fgetc(f);if(n<0)$fatal(1,"truncated");
     data=n;addr=i;@(negedge clk);
   end
   $fclose(f);
   wr=0;rst=0;frame=1;shown=1;@(negedge clk);frame=0;
   fd=$fopen("rgb444.raw","wb");z=0;
   for(v=0;v<750;v=v+1)for(h=0;h<1650;h=h+1)begin
     x=0;y=0;
     if(v>=25&&v<745&&h>=260&&h<1540)begin x=h-260;y=v-25;end
     @(negedge clk);
     if(d.late)$fatal(1,"band missed deadline");
     if(v>=25&&v<745&&h>=270&&h<1550)begin
       if(^color===1'bx)$fatal(1,"X at %d,%d",h,v);
       $fwrite(fd,"%c%c",{4'b0,color[11:8]},color[7:0]);z=z+1;
     end
   end
   $fclose(fd);
   if(z!=921600||d.band!=89||d.st!=0)$fatal(1,"frame incomplete");
   $display("PASS frame 270, %0d valid pixels, 90 bands, no late band",z);$finish;
 end
endmodule

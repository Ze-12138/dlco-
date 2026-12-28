`timescale 1ns/1ps
module clk_gen(input clk_in,hd,output pixel,locked);
 assign pixel=clk_in; assign locked=1;
endmodule
module tb_vga;
 reg clk=0,btn=0;
 always #12.5 clk=~clk;
 wire hs,vs; wire [3:0] r,g,b;
 reg ck=1,dat=1,key_ok=0;
 street_top dut(clk,btn,ck,dat,r,g,b,hs,vs);
 task send(input [7:0] value);
   reg [10:0] packet; integer k;
   begin
     packet={1'b1,~^value,value,1'b0};
     for(k=0;k<11;k=k+1)begin
       dat=packet[k];repeat(9) @(negedge clk);
       ck=0;repeat(12) @(negedge clk);ck=1;repeat(8) @(negedge clk);
     end
   end
 endtask
 initial begin
   // Exercise both synchronizers while the first frame is in vertical blanking.
   wait(btn==1);repeat(100) @(negedge clk);
   send(8'h1d);
   if(dut.nav.held[0]!==1'b1)$fatal(1,"synchronized W make");
   send(8'he0);send(8'h75);
   if(dut.nav.held[6]!==1'b1)$fatal(1,"synchronized Up make");
   send(8'hf0);send(8'h1d);send(8'he0);send(8'hf0);send(8'h75);
   if(dut.nav.held!==9'd0)$fatal(1,"synchronized key release");
   key_ok=1;
 end
 reg [45:0] valid,h,v;
 always @(posedge clk) begin
   h<={h[44:0],dut.hs};v<={v[44:0],dut.vs};valid<={valid[44:0],dut.valid};
 end
 task window(input integer line,first);
 integer i,lit;
 begin
   @(negedge clk);dut.raster.y=line;dut.raster.x=first;
   lit=0;
   repeat(160) begin
      @(negedge clk);
      if(hs!==h[45] || vs!==v[45]) $fatal(1,"sync latency");
      if(valid[45])begin
        if(^{r,g,b}===1'bx)$fatal(1,"unknown colour");
        if({r,g,b}!=0) lit=lit+1;
      end else if({r,g,b}!==0)$fatal(1,"blank colour");
   end
   if(lit==0)$fatal(1,"active window empty");
 end endtask
 // Compare RGB on the actual output pins across whole rows, including
 // both edges, the 1023/1024 transition and the first blanking pixels.
 reg [11:0] expected[0:3839];
 task picture(input integer line,startx,width,base);
 integer i;
 begin
    @(negedge clk);dut.raster.y=line;dut.raster.x=startx-4;
    for(i=-49;i<width+3;i=i+1)begin
       @(negedge clk);
       if(i>=0 && i<width)begin
          if({r,g,b}!==expected[base+i])$fatal(1,"output mismatch at line %d, col %d, actual %h reference %h",line,i,{r,g,b},expected[base+i]);
       end else if(i>=-3 && {r,g,b}!==12'b0)$fatal(1,"leak into blanking");
    end
 end
 endtask
 reg [9:0] saved;
 initial begin
   repeat(10)@(negedge clk);btn=1;wait(key_ok);repeat(80)@(negedge clk);
   $readmemh("../build/edges.mem",expected);
   if(dut.hd!==1)$fatal(1,"720p default");
   send(8'h05);send(8'hf0);send(8'h05);
   send(8'h06);send(8'hf0);send(8'h06);
   if(dut.hd!==1 || dut.blank)$fatal(1,"unexpected mode change");
   picture(25,260,1280,0);picture(385,260,1280,1280);picture(744,260,1280,2560);
   window(25,180);window(744,1480);window(327,994);
   $display("PASS fixed 720p, PS/2, 3840 RGB samples, 46-cycle alignment");$finish;
 end
endmodule

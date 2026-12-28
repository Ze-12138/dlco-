`timescale 1ns / 1ps
// Start at sync. XGA (-/-) 136+160+1024+24 and 6+29+768+3.
// 720p (+/+) 40+220+1280+110 and 5+20+720+5.
module vga_ctrl(input pclk,reset,hd,output [10:0] col,output [9:0] row,
 output hsync,vsync,valid,frame_tick);
 reg [10:0] x;
 reg [9:0] y;
 wire [10:0] x0=hd?260:296;
 wire [9:0] y0=hd?25:35;
 wire last=x==(hd?1649:1343);
 always @(posedge pclk) begin
  if(reset) begin x<=0;y<=0;end
  else if(last) begin x<=0;y<=y==(hd?749:805)?0:y+1'b1;end
  else x<=x+1'b1;
 end
 assign valid=!reset && x>=x0 && x<(hd?1540:1320) && y>=y0 && y<(hd?745:803);
 assign col=valid?x-x0:0;
 assign row=valid?y-y0:0;
 assign hsync=hd ? x<40 : x>=136;
 assign vsync=hd ? y<5 : y>=6;
 assign frame_tick=!reset && last && y==(hd?749:805);
endmodule

`timescale 1ns/1ps
// Ray direction is in units of 1/32 screen pixel, world coordinates are Q8.
// Shared reciprocals, four clocks. Normalize to [1024,2048) for ROM lookup.
module reciprocal(input clk,input signed [15:0] dir,output reg [27:0] inv);
 reg [15:0] a; always @(posedge clk) a<=dir<0 ? -dir:dir;
 function [3:0] lead(input [15:0] x);
   integer i;
   begin lead=0;for(i=1;i<=15;i=i+1) if(x[i])lead=i;end
 endfunction
 wire [3:0] l=lead(a);
 reg [3:0] l1,l2; reg [15:0] norm;
 (* rom_style="block" *) reg [17:0] table_inv[0:1023];
 initial $readmemh("inv.mem",table_inv);
 reg [17:0] base;
 always @(posedge clk) begin
   l1<=l;norm<=a<<(15-l);
   l2<=l1;base<=table_inv[norm[14:5]];
   inv<=({10'b0,base}<<10)>>l2;
 end
endmodule

// Seven clocks from reciprocal to point. Front/side/ground intersections
// share this path. A miss always loses to a valid positive depth.
module surface(input clk,input [27:0] inv,input signed [15:0] dir,delta,du,dv,ou,ov,
 output reg [15:0] depth,output reg signed [17:0] u,v);
 wire [15:0] mag=delta<0 ? -delta:delta;
 wire big=|inv[27:24];
 wire [23:0] mul=big?inv[27:4]:inv[23:0];
 (* use_dsp="yes" *) reg [39:0] product;
 // Register replicated operands before the DSP columns, and retain
 // both product registers so arithmetic never directly drives a long bus.
 (* max_fanout=6 *) reg [23:0] inv_local;
 reg [15:0] mag_local;
 (* use_dsp="yes" *) reg [39:0] prod0;
 reg scale,scale0,scale1,miss0,miss1;
 (* use_dsp="yes" *) reg signed [32:0] a0,b0;
 reg [15:0] t0;
 wire [43:0] path=scale?{product,4'b0}:{4'b0,product};
 reg miss;
 reg [15:0] t,t1;
 (* use_dsp="yes" *) reg signed [32:0] a,b;
 (* shreg_extract="no" *) reg [31:0] d0,d1,d2;
 (* shreg_extract="no", max_fanout=6 *) reg signed [15:0] ru,rv;
 (* max_fanout=8 *) reg signed [15:0] ou1,ov1;
 always @(posedge clk) begin
   d0<={du,dv};d1<=d0;d2<=d1;{ru,rv}<=d2;
   ou1<=ou;ov1<=ov;
   inv_local<=mul;mag_local<=mag;
   prod0<=mag_local*inv_local;product<=prod0;
   scale0<=big;scale1<=scale0;scale<=scale1;
   miss<=miss1;miss1<=miss0;
   miss0<=dir==0 || (dir[15]!=delta[15]) || delta==0;
   t<=miss || |path[43:28] ? 16'hffff : path[27:12];
   a0<=$signed({1'b0,t})*ru; b0<=$signed({1'b0,t})*rv;t0<=t;
   a<=a0;b<=b0;t1<=t0;
   depth<=t1;
   u<=ou1+(a>>>15);v<=ov1+(b>>>15);
 end
endmodule

`ifndef YZ_RAM
module cuts(input clk,input [16:0] a,b, output reg [3:0] ta,tb);
 (* rom_style="block" *) reg [3:0] tree[0:131071];
 initial $readmemh("cross.mem",tree);
 always @(posedge clk) begin ta<=tree[a];tb<=tree[b];end
endmodule
`endif

module closest(input clk,input [39:0] a,b,output reg [39:0] q);
 always @(posedge clk) q<=a[39:24]<=b[39:24] ? a:b;
endmodule

module facade(input clk,input [16:0] addr,output reg [23:0] rgb, output reg solid);
 (* rom_style="block" *) reg [5:0] tile[0:131071];
 reg [23:0] pal[0:63];
 reg [5:0] idx;
 initial begin $readmemh("shop.mem",tile); $readmemh("shop_rgb.mem",pal);end
 always @(posedge clk) begin idx<=tile[addr];solid<=idx!=0;rgb<=pal[idx];end
endmodule


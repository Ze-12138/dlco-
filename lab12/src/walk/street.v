`timescale 1ns/1ps
module street_top(input clk_100m,cpu_resetn,PS2_CLK,PS2_DAT,
 output [3:0] vga_r,vga_g,vga_b, output vga_hs,vga_vs);
 wire clk,locked;

 // Cross the external signals before they feed any reset, FIFO or decode logic.
 // Keep clock and data delays identical ahead of the PS/2 edge detector.
 (* ASYNC_REG="TRUE", SHREG_EXTRACT="NO" *) reg [1:0] key_clk=3,key_dat=3,reset_n=0,lock_ok=0;
 always @(posedge clk) begin
   key_clk<={key_clk[0],PS2_CLK};
   key_dat<={key_dat[0],PS2_DAT};
   reset_n<={reset_n[0],cpu_resetn};
   lock_ok<={lock_ok[0],locked};
 end
 reg [2:0] rs=7;
 always @(posedge clk) rs <= !lock_ok[1] || !reset_n[1] ? 7 : rs>>1;
 wire rst=rs[0];
 wire ready; wire [7:0] data;
 ps2_keyboard kbd(.clk(clk),.clrn(~rst),.ps2_clk(key_clk[1]),.ps2_data(key_dat[1]),
   .data(data),.ready(ready),.nextdata_n(!ready));
 // Single 74.25 MHz pixel domain. No keyboard-dependent clock switching.
 wire hd=1'b1;
 clk_gen clock_unit(.clk_in(clk_100m),.hd(hd),.pixel(clk),.locked(locked));

 reg [6:0] drain=127;
 always @(posedge clk) begin

   if(rst) drain<=127;
   else if(drain!=0) drain<=drain-1'b1;
 end
 wire blank=rst || |drain;
 wire hs,vs,valid,step;
 wire [10:0] hx;wire [9:0] vy;
 vga_ctrl raster(clk,blank,hd,hx,vy,hs,vs,valid,step);
 wire signed [15:0] px,pz; wire [9:0] yaw,pitch;
 wire [15:0] frame;
 walk nav(clk,rst,step,ready,data,px,pz,yaw,pitch,frame);
 wire [11:0] color;
 render gpu(clk,hd,px,pz,yaw,pitch,frame,hx,vy,color);
 wire [2:0] sync;
 delay #(.W(3),.N(46)) pipe(clk,{valid,hs,vs},sync);
 wire leaving; wire [4:0] fade;
 hoshi_reboot leave_walk(clk,rst,ready,data,2'b00,leaving,fade);
 hoshi_fade transition(clk,fade,sync[2]&&!blank ? color:12'h000,
                        !blank&&sync[1],!blank&&sync[0],{vga_r,vga_g,vga_b},vga_hs,vga_vs);
endmodule
module delay #(parameter W=1, N=1)(input clk,input [W-1:0] a,output [W-1:0] b);
 reg [W-1:0] q[0:N-1]; integer i;
 always @(posedge clk) begin
   q[0]<=a;
   for(i=1;i<N;i=i+1) q[i]<=q[i-1];
 end
 assign b=q[N-1];
endmodule

module walk(input clk,rst,frame_tick,ready,input [7:0] key,
 output reg signed [15:0] px,pz, output reg [9:0] yaw,pitch, output reg [15:0] frame);
 reg ext,release_key;
 reg [8:0] held;
 always @(posedge clk) begin
   if(rst) begin held<=0; ext<=0; release_key<=0;end
   else if(ready) begin
     if(key==8'he0) ext<=1;
     else if(key==8'hf0) release_key<=1;
     else begin
       case({ext,key})
         9'h01d:held[0]<=!release_key;
         9'h01b:held[1]<=!release_key;
         9'h01c:held[2]<=!release_key;
         9'h023:held[3]<=!release_key;
         9'h16b:held[4]<=!release_key;
         9'h174:held[5]<=!release_key;
         9'h175:held[6]<=!release_key;
         9'h172:held[7]<=!release_key;
         9'h02d:held[8]<=!release_key;
       endcase
       ext<=0;release_key<=0;
     end
   end
 end
 reg signed [15:0] sine[0:1023];
 initial $readmemh("sine.mem",sine);
 reg signed [15:0] sn,cs;
 wire [9:0] yc=yaw+10'd256;
 always @(posedge clk) begin sn<=sine[yaw]; cs<=sine[yc]; end
 wire forward=held[0]^held[1], lateral=held[2]^held[3];
 wire signed [5:0] speed=forward&&lateral ? 6'sd8 : 6'sd11;
 wire signed [5:0] f=forward ? (held[0]?speed:-speed):0;
 wire signed [5:0] r=lateral ? (held[3]?speed:-speed):0;
 reg signed [22:0] mx,mz;
 reg signed [5:0] f1,r1;
 always @(posedge clk) begin
   f1<=f; r1<=r;
   mx<=sn*f1+cs*r1; mz<=cs*f1-sn*r1;
 end
 wire signed [15:0] nx=px+((mx+8192)>>>14), nz=pz+((mz+8192)>>>14);
 // Three posts and a pair of benches at each 16 m interval.
 function blocked(input signed [15:0] x,z);
   reg [11:0] d,l;
   begin
    d=z[11:0]; if(d>2048)d=-d;
    l=z[11:0]-1360; if(l>2048)l=-l;
    blocked=(l<125 && ((x>181 && x<359)||(x> -966 && x< -826))) ||
     (d<337 && x>418 && x<1340) || (d<136 && x< -976) || (z>835 && z<1005 && x> -940 && x< -788);
   end
 endfunction
 // Keyboard inputs persist until a break code. Compute step candidates
 // ahead of vertical blank to keep collision tests off the fanout path.
 reg signed [15:0] step_x,step_z;
 reg clear_x,clear_z;
 always @(posedge clk) begin
   step_x<=nx; step_z<=nz;
   clear_x<=nx>=-1200 && nx<=1570 && !blocked(nx,pz);
   clear_z<=nz>=-11520 && nz<=11520 && !blocked(px,nz);
 end
 wire signed [10:0] pnew=$signed(pitch)+(held[6]?3:0)-(held[7]?3:0);
 always @(posedge clk) begin
   if(rst || held[8]) begin
     px<=354; pz<=-16'sd6120; yaw<=-39; pitch<=30;frame<=0;
   end else if(frame_tick) begin
     frame<=frame+1;
     if(clear_x) px<=step_x;
     if(clear_z) pz<=step_z;
     yaw<=yaw+(held[5]?4:0)-(held[4]?4:0);
     pitch<=pnew>249 ? 249 : pnew< -229 ? -229:pnew;
   end
 end
endmodule

module viewray(input clk,hd,input [9:0] yaw,pitch,input [10:0] col,input [9:0] row,
 output reg signed [15:0] dx,dy,dz);
 reg signed [15:0] sine[0:1023];
 initial $readmemh("sine.mem",sine);
 reg signed [15:0] sy,cy,sp,cp;
 wire [9:0] yc=yaw+10'd256, pc=pitch+10'd256;
 // Scale the sampling grid before rotation. Preserve 430/600 vertical focal
 // ratio, using 25 or 26.6667 ray units per pixel. Keep all 11 column bits.
 wire signed [11:0] ix=$signed({1'b0,col})-(hd?12'sd640:12'sd512);
 wire signed [11:0] iy=(hd?12'sd360:12'sd384)-$signed({2'b0,row});
 (* use_dsp="no" *) reg signed [28:0] xs,ys;
 reg signed [11:0] ix1,iy1;
 reg signed [16:0] scale1;
 wire signed [16:0] scale=hd?17'sd54613:17'sd51200;
 wire signed [15:0] right=(xs+29'sd1024)>>>11;
 wire signed [15:0] up=(ys+29'sd1024)>>>11;
 reg signed [15:0] right1,right2,fw,vert,v1;
 reg signed [31:0] a,b,c,d,j,k,m,n;
 always @(posedge clk) begin
   sy<=sine[yaw];cy<=sine[yc];sp<=sine[pitch];cp<=sine[pc];
   ix1<=ix;iy1<=iy;scale1<=scale;
   xs<=ix1*scale1;ys<=iy1*scale1;
   right1<=right;
   a<=cp*16'sd13760;b<=up*sp;c<=sp*16'sd13760;d<=up*cp;
   fw<=(a-b)>>>14;vert<=(c+d)>>>14;right2<=right1;
   j<=fw*sy;k<=right2*cy;m<=fw*cy;n<=right2*sy;v1<=vert;
   dx<=(j+k)>>>14;dz<=(m-n)>>>14;dy<=v1;
 end
endmodule

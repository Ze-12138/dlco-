`timescale 1ns/1ps
// Pipelined vector CORDIC. Angles are unsigned turns, 65536 units/rev.
module polar(input clk,input signed [18:0] u,v,output [15:0] angle,output signed [18:0] length);
 wire signed [18:0] x[0:13],y[0:13];
 wire [15:0] a[0:13];
 assign x[0]=u<0 ? -u:u;
 assign y[0]=u<0 ? -v:v;
 assign a[0]=u<0 ? 16'h8000:0;
 genvar i;
 generate for(i=0;i<13;i=i+1) begin:step
   localparam [15:0] da=i==0?8192:i==1?4836:i==2?2555:i==3?1297:i==4?651:i==5?326:i==6?163:i==7?81:i==8?41:i==9?20:i==10?10:i==11?5:3;
   reg signed [18:0] p,q; reg [15:0] t;
   wire signed [18:0] sx=$signed(x[i])>>>i,sy=$signed(y[i])>>>i;
   always @(posedge clk) begin
     p<=y[i][18] ? x[i]-sy : x[i]+sy;
     q<=y[i][18] ? y[i]+sx : y[i]-sx;
     t<=y[i][18] ? a[i]-da : a[i]+da;
   end
   assign x[i+1]=p; assign y[i+1]=q; assign a[i+1]=t;
 end endgenerate
 assign angle=a[13]; assign length=x[13];
endmodule

module skybank #(parameter FILE="sky0.mem")(input clk,input [15:0] addr, output reg [23:0] c);
 (* rom_style="block" *) reg [7:0] tex[0:65535];
 (* rom_style="distributed" *) reg [23:0] lut[0:255];
 initial begin $readmemh(FILE,tex);$readmemh("sky_rgb.mem",lut);end
 reg [7:0] entry,entry_d; reg [15:0] address;
 always @(posedge clk) begin address<=addr;entry<=tex[address];entry_d<=entry;c<=lut[entry_d];end
endmodule

module dusk(input clk,input signed [15:0] dx,dy,dz,input [15:0] frame,output reg [23:0] rgb);
 wire [15:0] az,el,azi;wire signed [18:0] planar,up;
 wire signed [31:0] raised=dy*16'sd26981;
 polar azimuth(clk,{{1{dz[15]}},dz,2'b0},{{1{dx[15]}},dx,2'b0},az,planar);
 delay #(19,13) du(clk,raised[30:12],up); // Q14 CORDIC gain with extra guard bits
 polar latitude(clk,planar,up,el,);
 delay #(16,13) da(clk,az,azi);
 wire [15:0] u=azi^16'h8000;
 wire [13:0] v=el[15]?0:el>=16320?14'd16320:el[13:0];
 wire [8:0] x0=u[15:7]+u[6],x1=u[15:7];
 wire [6:0] y0=v[13:7]+v[6],y1=v[13:7];
 wire [23:0] banks[0:3];
 skybank #("sky0.mem") b0(clk,{y0,x0},banks[0]);
 skybank #("sky1.mem") b1(clk,{y0,x1},banks[1]);
 skybank #("sky2.mem") b2(clk,{y1,x0},banks[2]);
 skybank #("sky3.mem") b3(clk,{y1,x1},banks[3]);
 wire [1:0] sel;wire [3:0] tx,ty;
 delay #(10,4) frac(clk,{v[6],u[6],u[5:2],v[5:2]},{sel,tx,ty});
 function [7:0] lerp(input [7:0] a,b,input [3:0] w);
    reg [12:0] s;
    begin s=a*(16-w)+b*w;lerp=s[11:4];end
 endfunction
 reg [3:0] vv;
 always @(posedge clk) vv<=ty;
 wire [23:0] px[0:3];
 assign px[0]=banks[sel];assign px[1]=banks[sel^2'b01];
 assign px[2]=banks[sel^2'b10];assign px[3]=banks[sel^2'b11];
 wire [23:0] smoothsky;
 genvar n;
 generate for(n=0;n<3;n=n+1)begin:channel
   reg [7:0] top,bot,p;
   always @(posedge clk) begin
     top<=lerp(px[0][8*n+:8],px[1][8*n+:8],tx);
     bot<=lerp(px[2][8*n+:8],px[3][8*n+:8],tx);
     p<=lerp(top,bot,vv);
   end
   assign smoothsky[8*n+:8]=p;
 end endgenerate
 // Sparse sub-texel stars fixed on the celestial sphere.
 reg [15:0] seed,hash;
 reg [6:0] phase;
 reg [7:0] star3,star4;
 wire [15:0] us;wire [13:0] vs;
 delay #(30,2) pos(clk,{u,v},{us,vs});
 always @(posedge clk) begin
   seed<=u[15:6]*16'd3571 ^ v[13:6]*16'd5101;
   hash<=(seed^(seed>>7))*16'd49157;
   phase<=frame[7:1]+seed[7:1];
   star3<=vs>3500 && vs<15900 && hash[4:0]==3 &&
           (us[5:4]==hash[6:5]) && (vs[5:4]==hash[8:7]) ?
           8'd55+{1'b0,hash[14:9]}+(phase[6]?~phase[5:0]:phase[5:0]) : 0;
   star4<=star3;
 end
 function [7:0] add(input [7:0] a,b);
   reg [8:0] s;
   begin s=a+b;add=s[8]?255:s[7:0];end
 endfunction
 wire [7:0] star6;delay #(8,2) align_star(clk,star4,star6);
 reg [23:0] lit,late;
 always @(posedge clk) lit<={add(smoothsky[23:16],star6),add(smoothsky[15:8],star6),add(smoothsky[7:0],star6)};
 wire [15:0] lon;wire [13:0] lat;
 delay #(30,7) ridge(clk,{u,v},{lon,lat});
 reg [11:0] hills[0:1023];
 initial $readmemh("hills.mem",hills);
 wire [11:0] mountain=hills[lon[15:6]];
 (* rom_style="distributed" *) reg [11:0] foothill[0:1023];
 initial $readmemh("foothill.mem",foothill);
 wire [11:0] ridge2=foothill[lon[15:6]];
 wire [15:0] moonx=lon-16'd48200;
 wire [13:0] moony=lat-14'd2140;
 wire [15:0] ax=moonx[15]?-moonx:moonx;
 wire [13:0] ay=moony[13]?-moony:moony;
 wire [16:0] md=ax>ay ? ax+(ay>>1):ay+(ax>>1);
 reg [16:0] moon;
 reg hill_a,hill_b;
 reg [23:0] finish;
 always @(posedge clk) begin
   moon<=md; hill_a<=lat<mountain; hill_b<=lat<ridge2;late<=lit;
   if(hill_a) finish<=hill_b ? 24'h393247 : 24'h5d475f;
   else if(moon<272) finish<=24'hfff9d3;
   else if(moon<530) finish<={add(late[23:16],28),add(late[15:8],24),late[7:0]};
   else finish<=late;
   rgb<=finish;
 end
endmodule

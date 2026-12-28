// 4-way parity interleave. Texel centres are at u=16i+8 and v=8j+4.
// All axes wrap over one 16m bay, including negative world coordinates.
`timescale 1ns/1ps
(* use_dsp="no" *) module wall_filter(input clk,input signed [17:0] u,v,output reg [23:0] colour);
 wire [11:0] x=u+12'd2040;
 wire [9:0] y=v-10'd4;
 (* rom_style="block" *) reg [7:0] b00[0:8191],b01[0:8191],b10[0:8191],b11[0:8191];
 (* rom_style="distributed" *) reg [23:0] paint[0:255];
 initial begin
   $readmemh("plaster00.mem",b00);$readmemh("plaster01.mem",b01);
   $readmemh("plaster10.mem",b10);$readmemh("plaster11.mem",b11);
   $readmemh("lime.mem",paint);
 end
 reg [6:0] xe,xo;
 reg [5:0] ye,yo;
 reg [7:0] m00,m01,m10,m11;
 reg [4:0] fx0,fx;
 reg [3:0] fy0,fy1,fy;
 reg [11:0] even_row,odd_row;
 reg [7:0] light;
 // Reverse the weights on odd cells to avoid shuffling the memory ports.
 always @(posedge clk) begin
   xe<=x[11:5]+x[4]; xo<=x[11:5];
   ye<=y[9:4]+y[3]; yo<=y[9:4];
   fx0<=x[4]?5'd16-x[3:0]:{1'b0,x[3:0]};
   fy0<=y[3]?4'd8-y[2:0]:{1'b0,y[2:0]};
   m00<=b00[{ye,xe}]; m01<=b01[{ye,xo}];
   m10<=b10[{yo,xe}]; m11<=b11[{yo,xo}];
   fx<=fx0;fy1<=fy0;fy<=fy1;
   even_row<=m00*(5'd16-fx)+m01*fx;
   odd_row<=m10*(5'd16-fx)+m11*fx;
   light<=(even_row*(16'd8-fy)+odd_row*fy+16'd64)>>7;
   colour<=paint[light];
 end
endmodule

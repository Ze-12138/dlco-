`timescale 1ns/1ps
module tb_view;
 reg clk=0,hd=0;always #5 clk=~clk;
 reg [10:0] col=0;reg [9:0] row=0,yaw=0,pitch=0;
 wire signed [15:0] dx,dy,dz;
 viewray cam(clk,hd,yaw,pitch,col,row,dx,dy,dz);
 task test(input integer c,r,a,p,x,y,z);
 begin
   col=c;row=r;yaw=a;pitch=p;repeat(9) @(negedge clk);
   if(dx!==x || dy!==y || dz!==z)$fatal(1,"ray %d %d %d at %d %d",dx,dy,dz,col,row);
 end endtask
 initial begin
   hd=1;test(640,360,0,0,0,0,13760);
   test(640,360,0,256,0,13760,0);test(640,360,0,-256,0,-13760,0);
   test(0,0,0,0,-17067,9600,13760);test(1279,719,0,0,17040,-9573,13760);
   test(1024,360,0,0,10240,0,13760);
   $display("PASS 720p grid, corner rays, vertical FoV, column 1024 and axis turns");$finish;
 end
endmodule

module tb_walk;
 reg clk=0,rst=1,ck=1,dat=1,tick=0;
 always #5 clk=~clk;
 wire [7:0] key; wire ready;
 wire signed [15:0] px,pz;wire [9:0] yaw,pitch; wire [15:0] frames;
 ps2_keyboard kbd(.clk(clk),.clrn(~rst),.ps2_clk(ck),.ps2_data(dat),.data(key),
   .ready(ready),.nextdata_n(!ready));
 walk nav(clk,rst,tick,ready,key,px,pz,yaw,pitch,frames);
 task send(input [7:0] v);
   integer k;reg [10:0] word;
   begin
     word={1'b1,~^v,v,1'b0};
     for(k=0;k<11;k=k+1)begin
       dat=word[k]; repeat(5)@(negedge clk);ck=0;
       repeat(7)@(negedge clk);ck=1;repeat(4)@(negedge clk);
     end
     dat=1;repeat(10)@(negedge clk);
   end
 endtask
 task steps(input integer n); integer k;
   begin for(k=0;k<n;k=k+1) begin
     repeat(8) @(negedge clk);tick=1;@(negedge clk);tick=0;
     if(px < -1200 || px>1570 || pz < -11520 || pz>11520)$fatal(1,"bounds");
     if(nav.blocked(px,pz))$fatal(1,"collision at %d %d",px,pz);
   end end
 endtask
 task off(input [7:0] c);begin send(240);send(c);end endtask
 task arrow(input [7:0] c);begin send(224);send(c);end endtask
 task drop(input [7:0] c);begin send(224);off(c);end endtask
 integer saved;
 initial begin
   repeat(10)@(negedge clk);rst=0;
   send('h1d);steps(10);
   if(pz<=-6030 || px>=354)$fatal(1,"W %d %d",px,pz);
   off('h1d);saved=pz;steps(6);if(pz!=saved)$fatal(1,"break");
   send('h1b);steps(10);off('h1b);
   if(pz!=-6120)$fatal(1,"S %d",pz);
   send('h1c);steps(157);off('h1c);if(px> -1180)$fatal(1,"A");
   send('h23);steps(290);off('h23);if(px<1550)$fatal(1,"D");
   arrow('h74);arrow('h75);steps(100);drop('h75);drop('h74);
   if(yaw!=361 || pitch!=249)$fatal(1,"right/up %d %d",yaw,pitch);
   arrow('h6b);arrow('h72);steps(200);drop('h72);drop('h6b);
   if(yaw!=585 || $signed(pitch)!=-229)$fatal(1,"left/down %d %d",yaw,$signed(pitch));
   send('h2d);off('h2d);
   if(px!=354 || pz!=-6120 || pitch!=30 || yaw!=985)$fatal(1,"reset");
   send('h1d);arrow('h74);steps(256);drop('h74);steps(1850);off('h1d);
   $display("PASS PS2 set2 WASD, arrows, simultaneous turns, break, bounds, R, %d frames",frames);
   $finish;
 end
endmodule

`timescale 1ns/1ps
`ifdef GAME
module clk_gen(input clk_in,output clk40,clk200,locked);
 assign clk40=clk_in;assign clk200=clk_in;assign locked=1;
endmodule
`else
module clk_gen(input clk_in,hd,output pixel,locked);
 assign pixel=clk_in;assign locked=1;
endmodule
`endif

module tb;
 reg clock=0,resetn=0,pclk=1,data=1;
 always #5 clock=~clock;
`ifdef HOME
 hoshi_top u(.clk_100m(clock),.cpu_resetn(resetn),.PS2_CLK(pclk),.PS2_DAT(data));
 `define BOOT u.launch
`elsif GAME
 lab12_top u(.clk_100m(clock),.cpu_resetn(resetn),.PS2_CLK(pclk),.PS2_DAT(data),
   .SW(16'b0),.btnc(1'b0),.ACL_MISO(1'b0),.SD_MISO(1'b1));
 `define BOOT u.leave_game
`else
 street_top u(.clk_100m(clock),.cpu_resetn(resetn),.PS2_CLK(pclk),.PS2_DAT(data));
 `define BOOT u.leave_walk
`endif
 // Only shorten the pre-switch delay. Keep the actual PS/2 input and ICAP pins.
 defparam `BOOT.STEP_BITS=4;
 task automatic send(input [7:0] v,input bad);
 reg [10:0] packet; integer j;
 begin
   packet={1'b1,!(^v)^bad,v,1'b0};
   for(j=0;j<11;j=j+1)begin
     data=packet[j];repeat(7)@(negedge clock);pclk=0;repeat(9)@(negedge clock);
     pclk=1;repeat(6)@(negedge clock);
   end
   repeat(11)@(negedge clock);
 end endtask
 task automatic push(input [7:0] v);begin send(v,0);end endtask
 task automatic release_code(input [7:0] v);begin push(8'hf0);push(v);end endtask
 task automatic tap(input [7:0] v);begin push(v);release_code(v);end endtask
 task automatic right;begin push(8'he0);push(8'h74);push(8'he0);release_code(8'h74);end endtask
 task automatic quiet;
 begin
   if(`BOOT.busy!==0||`BOOT.icap.n!=0||`BOOT.selected!==0)$fatal(1,"unexpected launch");
 end endtask
 task automatic start;
 begin
   resetn=0; repeat(32)@(negedge clock);
   `BOOT.icap.n=0; `BOOT.icap.target=32'hffffffff;
   resetn=1; repeat(32)@(negedge clock);quiet();
 end endtask
 task automatic verify(input [31:0] address);
 begin
   repeat(600)@(negedge clock);
   if(`BOOT.icap.n!=8||`BOOT.icap.target!==address||`BOOT.selected!==0||`BOOT.fade!==17)
    $fatal(1,"bad target or sequence %h edge count %d",`BOOT.icap.target,`BOOT.icap.n);
   if({u.vga_r,u.vga_g,u.vga_b}!==0)$fatal(1,"not faded to black");
`ifdef HOME
   if(u.LED!==16'hffff)$fatal(1,"missing LED chase");
`endif
`ifdef GAME
   if(u.SD_CS!==1||u.SD_SCK!==0)$fatal(1,"SD not idle");
`endif
   $display("PASS WBSTAR %08h, 8 consecutive X32 writes, single IPROG, black output",address);
 end endtask
 initial begin
  start();
`ifdef HOME
  release_code(8'h5a);quiet();tap(8'h07);quiet();
  right();send(8'h5a,1);release_code(8'h5a);quiet();
  push(8'h5a);push(8'h5a);quiet();right();quiet();
  release_code(8'h5a);verify(32'h00400000);
  start();right();right();tap(8'h5a);verify(32'h00800000);
  start();tap(8'h5a);quiet();tap(8'h34);tap(8'h1c);tap(8'h3a);tap(8'h24);
  tap(8'h5a);verify(32'h00400000);
  start();tap(8'h5a);tap(8'h1d);tap(8'h1c);tap(8'h4b);tap(8'h42);
  push(8'he0);push(8'h5a);push(8'he0);release_code(8'h5a);verify(32'h00800000);
  start();right();push(8'h5a);tap(8'h76);release_code(8'h5a);quiet();
  start();repeat(3)right();tap(8'h5a);if(u.shell.page!=4)$fatal(1,"music");tap(8'h76);
  right();tap(8'h5a);if(u.shell.page!=5)$fatal(1,"video");tap(8'h76);
  right();if(u.shell.sel!=0)$fatal(1,"five icons");tap(8'h5a);if(u.shell.page!=1)$fatal(1,"terminal");
  tap(8'h1c);tap(8'h2d);tap(8'h2c);tap(8'h5a);if(u.shell.answer!=3)$fatal(1,"ART removed");
  tap(8'h76);repeat(3)right();tap(8'h5a);tap(8'h74);if(u.shell.run)$fatal(1,"auto start");
  right();if(!u.shell.short_song)$fatal(1,"track");tap(8'h5a);if(!u.shell.run)$fatal(1,"play");
  tap(8'h29);if(!u.shell.pause_req)$fatal(1,"pause");tap(8'h76);
  if(u.shell.run||!u.SD_CS)$fatal(1,"SD stop");quiet();
  $display("PASS icons, GAME / WALK commands, keypad Enter, ESC cancel, other apps stay local");
`else
  release_code(8'h07);tap(8'h76);tap(8'h5a);quiet();
  send(8'h07,1);release_code(8'h07);quiet();
  push(8'he0);push(8'h07);push(8'he0);release_code(8'h07);quiet();
  push(8'h07);push(8'h07);quiet();release_code(8'h07);verify(0);
  $display("PASS F12 release, parity rejection, extended key rejection, no ESC or Enter hijack");
`endif
  $finish;
 end
endmodule

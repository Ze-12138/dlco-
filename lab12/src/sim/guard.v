// Compile as SystemVerilog (Vivado File Type: SystemVerilog, or iverilog -g2012).
// Exercise the actual fade arithmetic, invalid destination filter and in-flight reset.
`timescale 1ns/1ps
module guard;
 reg clk=0,reset=1,valid=0;reg [7:0] scan=0;reg [1:0] request=0;
 wire busy;wire [4:0] stage;
 reg [4:0] level;reg [11:0] pixel;reg h,v;
 wire [11:0] rgb;wire hs,vs;
 always #5 clk=!clk;
 hoshi_reboot #(.STEP_BITS(3),.DESKTOP(1)) boot(clk,reset,valid,scan,request,busy,stage);
 hoshi_fade video(clk,level,pixel,h,v,rgb,hs,vs);
 task automatic key(input [7:0] b);
 begin valid=1;scan=b;@(negedge clk);valid=0;@(negedge clk);end endtask
 task automatic enter;
 begin key(8'h5a);key(8'hf0);key(8'h5a);end endtask
 integer f,n,scale;
 reg [11:0] ref_pixel;
 reg [1:0] sync;
 initial begin
   repeat(6)@(negedge clk);reset=0;
   request=3;enter();repeat(170)@(negedge clk);
   if(busy!==0||boot.icap.n!=0)$fatal(1,"reserved slot");
   request=0;enter();repeat(170)@(negedge clk);
   if(busy!==0||boot.icap.n!=0)$fatal(1,"unselected");
   request=1;enter();repeat(45)@(negedge clk);
   if(busy!==1||stage!==5)$fatal(1,"delay");
   reset=1;repeat(5)@(negedge clk);reset=0;
   repeat(140)@(negedge clk);if(busy!==0||boot.icap.n!=0)$fatal(1,"stale reboot");
   for(f=0;f<=17;f=f+1)begin
      scale=f<16?16-f:0;
      for(n=0;n<4096;n=n+1)begin
         level=f;pixel=n;h=n&1;v=(n>>1)&1;
         @(negedge clk);
         if((f||n)&&{rgb,hs,vs}!=={ref_pixel,sync})$fatal(1,"fade %d %d",f,n);
         ref_pixel[11:8]=((n>>8)*scale)/16;
         ref_pixel[7:4]=(((n>>4)&15)*scale)/16;
         ref_pixel[3:0]=((n&15)*scale)/16;
         sync={h,v};
      end
   end
   @(negedge clk);if({rgb,hs,vs}!=={ref_pixel,sync})$fatal(1,"tail");
   $display("PASS 73728 RGB444 and sync values; invalid slots blocked; reset before IPROG cancels");
   $finish;
 end
endmodule

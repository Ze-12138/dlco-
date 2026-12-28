// 7-series IPROG via ICAPE2, x32. SPI24 uses byte addresses.
// REQUEST is the desktop selection (1 game, 2 walk). Apps only accept F12.
// Wait for make AND break so the next image never inherits a held launch key.
`timescale 1ns/1ps
module hoshi_reboot #(parameter DESKTOP=0, parameter STEP_BITS=20)(
 input wire clk, rst, valid, input wire [7:0] scan, input wire [1:0] request,
 output reg busy, output reg [4:0] fade
);
 reg ext, brk, armed;
 reg [1:0] slot;
 reg [STEP_BITS-1:0] timer;
 reg [3:0] pc;
 reg [31:0] word;
 reg selected;
 wire [31:0] address = slot==1 ? 32'h00400000 : slot==2 ? 32'h00800000 : 0;
 wire [7:0] launch_key=DESKTOP ? 8'h5a : 8'h07;
 wire event_ok=(scan==launch_key) && (!ext || DESKTOP);
 // In the desktop the selected page is latched at the Enter make event.
 // Refuse reserved slot 3 and ignore unpaired releases or typematic repeats.
 always @(posedge clk) begin
   if(rst)begin
     ext<=0;brk<=0;armed<=0;slot<=0;busy<=0;fade<=0;timer<=0;
     selected<=0;pc<=0;word<=32'hffffffff;
   end else if(!busy)begin
     if(valid)begin
       if(scan==8'he0)ext<=1;
       else if(scan==8'hf0)brk<=1;
       else begin
         if(event_ok)begin
           if(!brk)armed<=1;
           else begin
             if(armed && (!DESKTOP || request==1 || request==2))begin
               slot<=DESKTOP ? request : 0;
               busy<=1;
             end
             armed<=0;
           end
         end
         ext<=0;brk<=0;
       end
     end
   end else if(fade<17)begin
     timer<=timer+1'b1;
     if(&timer)fade<=fade+1'b1;
   end else if(pc<8)begin
     selected<=1;
     case(pc)
       0:word<=32'hffffffff;
       1:word<=32'haa995566;
       2:word<=32'h20000000;
       3:word<=32'h30020001;
       4:word<=address;
       5:word<=32'h30008001;
       6:word<=32'h0000000f;
       7:word<=32'h20000000;
     endcase
     pc<=pc+1'b1;
   end else begin
     selected<=0;
     word<=32'hffffffff;
   end
 end
 wire [31:0] pins;
 genvar b;
 generate for(b=0;b<32;b=b+1) begin:bit_order
    assign pins[b]=word[(b/8)*8+7-(b%8)];
 end endgenerate
 // CSIB is high except for eight rising edges. No other ICAP clients.
 ICAPE2 #(.ICAP_WIDTH("X32"),.DEVICE_ID(32'h03631093)) icap(
     .CLK(clk),.CSIB(!selected),.RDWRB(1'b0),.I(pins),.O());
endmodule

// Preserve sync alignment. The factor is exactly 16/16 when idle.
// Use LUTs even on the DSP-constrained walk image.
(* use_dsp="no" *) module hoshi_fade(input clk,input [4:0] fade,
 input [11:0] color,input hs,vs,output reg [11:0] rgb,output reg h,v);
 reg [11:0] pixel;reg [4:0] gain;reg hh,vv;
 wire [8:0] r=pixel[11:8]*gain;
 wire [8:0] g=pixel[7:4]*gain;
 wire [8:0] b=pixel[3:0]*gain;
 always @(posedge clk)begin
   pixel<=color;gain<=fade>=16 ? 0 : 16-fade;hh<=hs;vv<=vs;
   rgb<={r[7:4],g[7:4],b[7:4]};h<=hh;v<=vv;
 end
endmodule

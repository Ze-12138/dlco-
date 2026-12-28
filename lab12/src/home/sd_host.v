// Compile as SystemVerilog (Vivado File Type: SystemVerilog, or iverilog -g2012).
// SDHC SPI mode 0. CMD17 only after initialization. No write commands.
// SCK /192 for init, /4 for data. Sample MISO one system tick before
// SCK falls, allowing 3 system ticks of settling after the previous fall.
module sd_host #(parameter POWER=800000, parameter STARTDIV=95)(
 input clk,reset,miso,req,input [31:0] lba,
 output reg cs,sck,mosi,online,fail,done,
 output wire take,output reg [8:0] pos,output reg [7:0] rx);
 localparam WAITP=0,CLOCKS=1,GAP=2,SEND=3,R1=4,EXTRA=5,IDLE=6,TOKEN=7,DATA=8,HIGH=9,LOW=10,TRAIL=11,STOP=12;
 reg [3:0] st;
 reg [5:0] cmd;
 reg [47:0] packet;
 reg [3:0] n;
 reg [23:0] waitcnt;
 reg [11:0] tries;
 reg [15:0] crc;
 reg [7:0] hi;
 reg [31:0] reply;
 reg [7:0] divider,tx;
 reg [2:0] bitidx;
 reg active,valid,shift_bit,last_bit;
 (* ASYNC_REG="TRUE", SHREG_EXTRACT="NO" *) reg [1:0] din;
 always @(posedge clk) din<={din[0],miso};
 wire [7:0] nextbyte=st==SEND ? packet[47:40] : 8'hff;
 always @(posedge clk)begin
   // Retire one tick after the falling edge. The two synchronizer
   // stages then contain the bit sampled three ticks after launch.
   valid<=last_bit;last_bit<=0;shift_bit<=0;
   if(shift_bit)rx<={rx[6:0],din[1]};
   if(reset||st==STOP)begin
     active<=0;mosi<=1;sck<=0;rx<=0;valid<=0;
   end else if(!active)begin
     if(!last_bit&&!valid&&st!=WAITP&&st!=IDLE)begin
       active<=1;divider<=0;tx<=nextbyte;mosi<=nextbyte[7];bitidx<=7;
     end
   end else if(divider==(online ? 1 : STARTDIV))begin
     divider<=0;sck<=!sck;
     if(sck)begin
       shift_bit<=1;
       if(bitidx==0)begin active<=0;last_bit<=1;mosi<=1;end
       else begin tx<={tx[6:0],1'b1};mosi<=tx[6];bitidx<=bitidx-1'b1;end
     end
   end else divider<=divider+1'b1;
 end
 function automatic [15:0] advance(input [15:0] c,input [7:0] d);
   reg [15:0] v;integer i;
   begin v=c^{d,8'h00};
     for(i=0;i<8;i=i+1)v=(v<<1)^(v[15]?16'h1021:16'd0);
     advance=v;
   end
 endfunction
 task automatic command(input [5:0] id,input [31:0] arg,input [7:0] check);
  begin
    cs<=1;cmd<=id;packet<={2'b01,id,arg,check};st<=GAP;
  end
 endtask
 task automatic bad;
  begin cs<=1;fail<=1;st<=STOP;end
 endtask
 assign take=valid&&st==DATA;
 always @(posedge clk)begin
   done<=0;
   if(reset)begin
     cs<=1;st<=WAITP;waitcnt<=0;online<=0;fail<=0;tries<=0;pos<=0;
   end else if(st==WAITP)begin
     waitcnt<=waitcnt+1'b1;
     if(waitcnt>=POWER)begin st<=CLOCKS;n<=11;end
   end else if(st==IDLE&&req)command(17,lba,8'hff);
   else if(valid)case(st)
     CLOCKS:if(n==0)command(0,0,8'h95);else n<=n-1'b1;
     GAP:begin cs<=0;st<=SEND;n<=5;end
     SEND:begin
       packet<={packet[39:0],8'hff};n<=n-1'b1;
       if(n==0)begin st<=R1;waitcnt<=0;end
     end
     R1:begin
       if(rx[7])begin
          waitcnt<=waitcnt+1'b1;
          if(waitcnt>=15)bad();
       end else case(cmd)
         0:if(rx==1)command(8,32'h1aa,8'h87);else bad();
         8,58:if(rx==(cmd==8 ? 1:0))begin n<=3;st<=EXTRA;end else bad();
         55:if(rx<=1)command(41,32'h40000000,1);else bad();
         41:if(rx==0)command(58,0,1);
            else if(rx==1&&!(&tries))begin tries<=tries+1'b1;command(55,0,1);end
            else bad();
         17:if(rx==0)begin st<=TOKEN;waitcnt<=0;end else bad();
         default:bad();
       endcase
     end
     EXTRA:begin
       reply<={reply[23:0],rx};n<=n-1'b1;
       if(n==0)begin
         if(cmd==8)begin
           if({reply[7:0],rx}==16'h01aa)command(55,0,1);else bad();
         end else if(reply[23:22]==3)begin cs<=1;st<=TRAIL;end
         else bad();
       end
     end
     TOKEN:begin
       waitcnt<=waitcnt+1'b1;
       if(rx==8'hfe)begin crc<=0;pos<=0;st<=DATA;end
       else if(rx!=255||waitcnt==262143)bad();
     end
     DATA:begin crc<=advance(crc,rx);pos<=pos+1'b1;if(pos==511)st<=HIGH;end
     HIGH:begin hi<=rx;st<=LOW;end
     LOW:begin
       if({hi,rx}!=crc)bad();else begin cs<=1;st<=TRAIL;end
     end
     TRAIL:begin done<=online;online<=1;st<=IDLE;end
     default:bad();
   endcase
 end
endmodule

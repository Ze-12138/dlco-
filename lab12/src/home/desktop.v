// Compile as SystemVerilog (Vivado File Type: SystemVerilog, or iverilog -g2012).
// Hoshi: one 74.25 MHz clock. SDHC interface is read-only.
module hoshi_top(input SD_MISO, output SD_RESET,SD_CS,SD_CMD,SD_SCK,input clk_100m,cpu_resetn,PS2_CLK,PS2_DAT,
 output [3:0] vga_r,vga_g,vga_b,output vga_hs,vga_vs,AUD_PWM,AUD_SD,output [15:0] LED);
 wire clk,lock;
 clk_gen pll(clk_100m,1'b1,clk,lock);
 (* ASYNC_REG="TRUE",SHREG_EXTRACT="NO" *) reg [1:0] ck=3,dt=3,rn=0,ok=0;
 always @(posedge clk)begin
    ck<={ck[0],PS2_CLK};dt<={dt[0],PS2_DAT};rn<={rn[0],cpu_resetn};ok<={ok[0],lock};
 end
 reg [3:0] drain=15;
 always @(posedge clk) drain<=(!rn[1]||!ok[1]) ? 15:drain>>1;
 wire reset=drain[0];
 wire ready,hs,vs,en,frame,pwm;
 wire [7:0] code;
 wire [10:0] x;wire [9:0] y;
 ps2_keyboard kb(.clk(clk),.clrn(~reset),.ps2_clk(ck[1]),.ps2_data(dt[1]),
   .data(code),.ready(ready),.nextdata_n(!ready),.overflow(),.sampling());
 vga_ctrl vg(clk,reset,1'b1,x,y,hs,vs,en,frame);
 wire [11:0] rgb;
 wire [1:0] destination;
 wire busy;
 wire [4:0] fade;
 assign SD_RESET=0;
 desktop shell(SD_MISO,SD_CS,SD_CMD,SD_SCK,clk,reset,frame,ready,code,x,y,rgb,pwm,destination);
 hoshi_reboot #(.DESKTOP(1)) launch(clk,reset,ready,code,destination,busy,fade);
 genvar i;
 generate for(i=0;i<8;i=i+1)begin:led_sweep
   assign LED[i]=busy && (fade[4] || fade[3:1]==i);
   assign LED[15-i]=LED[i];
 end endgenerate
 reg [32:0] pipe;
 always @(posedge clk)pipe<={pipe[29:0],en,hs,vs};
 hoshi_fade transition(clk,fade,pipe[32]&&!reset ? rgb:12'h000,
     !reset&&pipe[31],!reset&&pipe[30],{vga_r,vga_g,vga_b},vga_hs,vga_vs);
 assign AUD_SD=!reset;
 assign AUD_PWM=pwm ? 1'bz:1'b0;
endmodule

module desktop(input miso,output cs,mosi,sck,input clk,reset,frame,ready,input [7:0] key,input [10:0] x,input [9:0] y,
 output [11:0] rgb,output pwm,output reg [1:0] destination);
 localparam HOME=0,TERM=1,GAME=2,WALK=3,MUSIC=4,VIDEO=5;
 reg [2:0] page,sel;
 reg [15:0] tick;
 reg [5:0] subsec;
 reg [23:0] bcd;
 reg [7:0] keys[0:255];initial $readmemh("keys.mem",keys);
 wire [7:0] letter=keys[key];
 reg ext,up,space_down,enter_down;
 wire make=ready&&!up&&key!=8'he0&&key!=8'hf0;
 wire left=ext&&key==8'h6b,right=ext&&key==8'h74,north=ext&&key==8'h75,south=ext&&key==8'h72;
 wire accept=key==8'h5a&&!enter_down,space=key==8'h29&&!space_down;
 reg [63:0] cmd;reg [3:0] count;reg [2:0] answer;
 reg run,pause_req,short_song,restart,r_down;
 wire [2:0] err;
 wire [15:0] elapsed,total_time;
 wire [7:0] volume;
 wire [11:0] color,gui;
 wire shown,paused,ended,waiting;
 wire movie=page==VIDEO;
 function automatic [23:0] second(input [23:0] a);
 begin
  if(a==24'h235959)second=0;
  else if(a[19:0]==20'h95959)second={a[23:20]+1'b1,20'b0};
  else if(a[15:0]==16'h5959)second={a[23:16]+1'b1,16'b0};
  else if(a[11:0]==12'h959)second={a[23:12]+1'b1,12'b0};
  else if(a[7:0]==8'h59)second={a[23:8]+1'b1,8'b0};
  else if(a[3:0]==9)second={a[23:4]+1'b1,4'b0};
  else second=a+1'b1;
 end endfunction
 task automatic open_page(input [2:0] p);
 begin
  // A full application is never replaced with the local preview.
  destination<=p==GAME ? 1 : p==WALK ? 2 : 0;
  page<=p==GAME||p==WALK ? HOME : p;if(p!=0)sel<=p-1'b1;
  cmd<=0;count<=0;answer<=0;
  run<=0;pause_req<=0;short_song<=0;restart<=0;
 end endtask
 always @(posedge clk)begin
  if(reset)begin
    open_page(0);sel<=0;tick<=0;subsec<=0;bcd<=0;ext<=0;up<=0;r_down<=0;space_down<=0;enter_down<=0;
  end else begin
   restart<=0;
   if(frame)begin
    tick<=tick+1'b1;
    if(subsec==59)begin subsec<=0;bcd<=second(bcd);end else subsec<=subsec+1'b1;
   end
   if(ready)begin
    if(key==8'he0)ext<=1;
    else if(key==8'hf0)up<=1;
    else begin
     ext<=0;up<=0;
     if(key==8'h2d)r_down<=!up;
     if(key==8'h29)space_down<=!up;
     if(key==8'h5a)enter_down<=!up;
    end
   end
   if(make&&(destination==0||key==8'h76))begin
    if(key==8'h76)open_page(HOME);
    else case(page)
     HOME:begin
      if(left||north)sel<=sel==0 ? 4:sel-1'b1;
      if(right||south)sel<=sel==4 ? 0:sel+1'b1;
      if(accept)open_page(sel+1'b1);
     end
     TERM:begin
      if(accept)begin
       case(cmd)
        "HELP":answer<=0;
        "SYS":answer<=1;
        "CLEAR",0:answer<=2;
        "GAME":open_page(GAME);
        "WALK":open_page(WALK);
        "MUSIC":open_page(MUSIC);
        "VIDEO":open_page(VIDEO);
        "EXIT":open_page(HOME);
        default:answer<=3;
       endcase
       cmd<=0;count<=0;
      end else if(key==8'h66&&count!=0)begin cmd<=cmd>>8;count<=count-1'b1;end
      else if(!ext&&letter!=0&&count<8)begin cmd<={cmd[55:0],letter};count<=count+1'b1;end
     end
     MUSIC,VIDEO:begin
      if(!movie&&(left||right))begin
        run<=0;pause_req<=0;short_song<=!short_song;
      end else if(accept||space||(key==8'h2d&&!r_down))begin
        if(!run||ended||err!=0||key==8'h2d)begin
          restart<=1;run<=1;pause_req<=0;
        end else pause_req<=!pause_req;
      end
     end
    endcase
   end
  end
 end
 playback player(clk,reset||restart,run,movie,short_song,pause_req,frame,miso,x,y,
   cs,sck,mosi,pwm,err,shown,paused,ended,waiting,color,elapsed,total_time,volume);
 display ui(clk,x,y,page,sel,tick,bcd,cmd,count,answer,run,short_song,err,paused,ended,waiting,
    elapsed,total_time,volume,gui);
 reg [10:0] badge;
 always @(posedge clk)badge<={badge[9:0],y>=36&&y<84&&((x>=1184&&x<1196)||(x>=1208&&x<1220))};
 assign rgb=movie&&shown&&run&&err==0 ? (paused&&badge[10]?12'hfff:color) : gui;
endmodule

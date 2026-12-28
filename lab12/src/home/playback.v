// Compile as SystemVerilog (Vivado File Type: SystemVerilog, or iverilog -g2012).
// Four 1/30 s video buffers, each with its own 800-sample audio block.
// Audio-only mode reuses the small RAM as four 1024-sample slots.
module playback #(parameter POWER=800000,STARTDIV=95)(
 input clk,reset,run,video,short_song,pause_req,frame,miso,input [10:0] x,input [9:0] y,
 output cs,sck,mosi,pwm,output [2:0] err, output reg shown,paused,ended,
 output wire waiting,output [11:0] color,output reg [15:0] elapsed,output [15:0] total_time,
 output reg [7:0] volume);
 wire stop=reset||!run;
 wire online,fail,take,done,req,payload,commit,last;
 wire [31:0] lba,duration;
 wire [8:0] pos;wire [7:0] rx;
 reg [2:0] wp,rp;
 reg [6:0] sector;
 reg complete;
 wire [2:0] fill=wp-rp;
 wire room=fill<4;
 sd_host #(.POWER(POWER),.STARTDIV(STARTDIV)) card(clk,stop,miso,req,lba,cs,sck,mosi,online,fail,done,take,pos,rx);
 sd_files fs(clk,stop,video,short_song,online,fail,take,done,room,pos,rx,req,lba,payload,commit,last,err,duration);
 reg [7:0] lowbyte;
 wire [9:0] waudio={sector[1:0],pos[8:1]};
 reg [9:0] sampleidx;
 reg [15:0] sample_q;
 (* ram_style="block" *)reg [15:0] samples[0:4095];
 always @(posedge clk)begin
   sample_q<=samples[{rp[1:0],sampleidx}];
   if(payload)begin
     lowbyte<=rx;
     if(pos[0]&&(!video||sector>=80))samples[{wp[1:0],waudio}]<={rx,lowbyte};
   end
   if(stop)begin wp<=0;sector<=0;complete<=0;end
   else if(commit)begin
     if(last||sector==(video?83:3))begin
       sector<=0;wp<=wp+1'b1;complete<=last;
     end else sector<=sector+1'b1;
   end
 end
 wire writepix=payload&&video&&sector<80;
 video_hd picture(clk,stop||!video,frame,shown,x,y,writepix,wp[1:0],{sector,pos},rx,rp[1:0],color);
 reg active,second_half;
 reg [26:0] phase;
 reg [14:0] within_sec;
 reg [31:0] frame_count,played;
 reg [7:0] ramp,duty;
 wire play_ok=active&&!paused&&!ended&&err==0;
 assign waiting=run&&!active&&!ended&&err==0;
 wire sample_tick=phase>=74226000;
 wire [31:0] song_samples=duration*24;
 reg [15:0] seconds;
 reg [31:0] counted;
 always @(posedge clk)begin
   if(stop)begin seconds<=0;counted<=0;end
   else if(counted+(video?30:1000)<=duration)begin
     seconds<=seconds+1'b1;counted<=counted+(video?30:1000);
   end
 end
 assign total_time=seconds;
 wire [7:0] level=sample_q[15] ? ~sample_q[15:8]:sample_q[15:8];
 assign pwm=ramp<duty;
 always @(posedge clk)begin
   ramp<=ramp+1'b1;
   if(stop)begin
     active<=0;rp<=0;sampleidx<=0;phase<=0;ended<=0;paused<=0;second_half<=0;
     shown<=0;elapsed<=0;within_sec<=0;played<=0;frame_count<=0;duty<=128;ramp<=0;volume<=0;
   end else begin
     if(ramp==0)duty<=play_ok ? (sample_q[15:8]^8'h80):128;
     if(frame)volume<=volume>>1;
     if(play_ok)begin
       phase<=sample_tick ? phase-74226000 : phase+24000;
       if(sample_tick)begin
         if(level>volume)volume<=level;
         if(within_sec==23999)begin within_sec<=0;elapsed<=elapsed+1'b1;end
         else within_sec<=within_sec+1'b1;
         played<=played+1'b1;
         if(!video)begin
           if(played+1>=song_samples)begin ended<=1;active<=0;end
           else if(sampleidx==1023)begin
             rp<=rp+1'b1;sampleidx<=0;
             if(fill<=1)active<=0;
           end else sampleidx<=sampleidx+1'b1;
         end else if(sampleidx<799)sampleidx<=sampleidx+1'b1;
       end
     end
     if(!video)paused<=pause_req;
     if((!video||frame)&&!ended&&err==0)begin
       if(video)paused<=pause_req;
       if(!active)begin
         if(fill>=3||(complete&&fill!=0))begin
           active<=1;shown<=1;sampleidx<=0;phase<=0;second_half<=0;
         end
       end else if(video&&!paused)begin
         if(!second_half)second_half<=1;
         else begin
           second_half<=0;phase<=0;sampleidx<=0;frame_count<=frame_count+1'b1;
           if(frame_count+1>=duration)begin ended<=1;active<=0;shown<=0;end
           else begin
             rp<=rp+1'b1;
             if(fill<=1)begin active<=0;shown<=0;end
           end
         end
       end
     end
   end
 end
endmodule


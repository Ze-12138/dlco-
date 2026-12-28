// Compile as SystemVerilog (Vivado File Type: SystemVerilog, or iverilog -g2012).
// 11 stages to VGA. Only the selected foreground tile row is read.

// Expanded size.vh
`define UI_PIXELS 165632


module display(input clk,input [10:0] xin,input [9:0] yin,input [2:0] page,sel,
 input [15:0] tick,input [23:0] bcd,input [63:0] cmd,input [3:0] count,input [2:0] answer,
 input run,short_song,input [2:0] err,input paused,ended,waiting,
 input [15:0] elapsed,total_time,input [7:0] volume,output reg [11:0] rgb);
 reg [10:0] x;reg [9:0] y;
 always @(posedge clk)begin x<=xin;y<=yin;end
 (* rom_style="block" *) reg [9:0] tiles[0:5699];


 reg [17:0] pal[0:255];reg [11:0] ink[0:63];
 reg [7:0] font[0:2047];
 reg signed [7:0] sine[0:255];
 initial begin
  $readmemh("map.mem",tiles);
  $readmemh("palette.mem",pal);$readmemh("ink.mem",ink);
  $readmemh("glyph.mem",font);$readmemh("sin.mem",sine);
 end
 wire win=page!=0&&x>=160&&x<1120&&y>=80&&y<640;
 wire body=win&&y>=144&&y<592;
 // Stage 2: compute row and column contributions independently.
 reg [12:0] base2,home2,sub2;
 reg [6:0] col2;
 reg win2,body2,hide2;
 reg [12:0] atlas3;
 reg [17:0] lake2,lake3,lake4,lake5,icon5;
 reg [7:0] low2,low3,low4;
 reg [9:0] tile4;
 wire [8:0] line=y[9:1];
 always @(posedge clk)begin
  case(page)
    1:base2<=3590;2:base2<=4010;3:base2<=4430;
    4:base2<=4850;5:base2<=5270;default:base2<=0;
  endcase
  case(y[9:4])
    5:sub2<=0;6:sub2<=60;7:sub2<=120;8:sub2<=180;
    37:sub2<=240;38:sub2<=300;default:sub2<=360;
  endcase
  home2<=y[9:4]*80+x[10:4];col2<=x[10:4];hide2<=page!=0&&y>=64;
  win2<=win;body2<=body;
  atlas3<=win2?(body2?0:base2+sub2+col2):(hide2?0:home2);
  low2<={y[3:0],x[3:0]};low3<=low2;low4<=low3;
  tile4<=tiles[atlas3];
  icon5<={tile4,low4};
  lake2<=line*640+x[10:1];lake3<=lake2;lake4<=lake3;lake5<=lake4;
 end
 wire [7:0] bg8;wire [5:0] ui8;
 shore_rom picture(clk,lake5,bg8);
 luma_rom icon_l(clk,icon5,ui8[3:0]);
 hue_rom icon_h(clk,icon5,ui8[5:4]);

 wire [10:0] cx=320+sel*160;
 function automatic [11:0] dist1(input [11:0] a,b);
    dist1=a>b?a-b:b-a;
 endfunction
 wire [11:0] fx=dist1(x,cx),fy=dist1(y,566);
 wire [6:0] ex=fx>45?fx-45:0,ey=fy>56?fy-56:0;
 wire [4:0] band=(x-672)>>4;
 reg [8:0] music;
 always @(posedge clk)if(!run)music<=0;else if(!paused&&!ended&&!waiting&&x==1&&y==1)music<=music+1'b1;
 wire [7:0] angle={music[6:0],1'b0}+band*17;
 wire signed [7:0] sn=sine[angle];
 wire [7:0] mag=sn<0?-sn:sn;
 wire [11:0] adx=dist1(x,442),ady=dist1(y,368);
 wire [10:0] dotx=442+$signed({{3{sine[music[7:0]][7]}},sine[music[7:0]]});
 wire [7:0] si=music[7:0]+64;
 wire [10:0] doty=368+$signed({{3{sine[si][7]}},sine[si]});
 // 56 columns of 16x32 terminal text. Retrieve one character per cycle.
 wire [5:0] col=(x-192)>>4;
 wire [3:0] row=(y-160)>>5;
 wire text_area=body&&x>=192&&x<1088&&y>=160&&y<576;
 wire timer=x>=1120&&x<1248&&y>=12&&y<44;
 function automatic [7:0] clockchar(input [2:0] n);
  case(n)
  0:clockchar=48+bcd[23:20];1:clockchar=48+bcd[19:16];3:clockchar=48+bcd[15:12];
  4:clockchar=48+bcd[11:8];6:clockchar=48+bcd[7:4];7:clockchar=48+bcd[3:0];
  default:clockchar=":";
  endcase
 endfunction
 function automatic [7:0] at(input [8*56-1:0] t,input [5:0] n);
    at=n>55?0:t[(55-n)*8+:8];
 endfunction
 // Text is left aligned by the generator's explicit shift on literal width.
 reg [7:0] ch;
 reg [11:0] tint;
 wire [39:0] current_text,end_text;
 reg [15:0] duration;
 always @(posedge clk) duration<=run&&total_time!=0 ? total_time : page==5 ? 36 : short_song ? 199 : 289;
 media_clock position_text(clk,ended ? duration:elapsed,current_text);
 media_clock length_text(clk,duration,end_text);

 always @* begin
  ch=0;tint=12'hdef;
  if(timer)ch=clockchar(x[6:4]-3'd6);
  else if(text_area)case(page)
   1:begin
    if(row==1)begin ch=at("HOSHI  /  COMMAND LINE                                  ",col-2);tint=12'h6ed;end
    if(answer==0)case(row)
     3:ch=at("HELP    SHOW COMMANDS        SYS     SYSTEM INFO        ",col-2);
     4:ch=at("GAME    HANABI RHYTHM        WALK    RIVER WALK         ",col-2);
     5:ch=at("MUSIC   SD MUSIC             VIDEO   SD MOVIE           ",col-2);
     6:ch=at("SDHC    FAT32                CLEAR   CLEAR SCREEN       ",col-2);
     7:ch=at("EXIT    BACK TO DESKTOP                                 ",col-2);
     default:;
    endcase
    else if(answer==1)case(row)
     3:ch=at("BOARD     NEXYS A7-100T     XC7A100T                    ",col-2);
     5:ch=at("DISPLAY   1280 X 720   60 HZ   RGB444                   ",col-2);
     7:ch=at("INPUT     PS/2     AUDIO    PWM                         ",col-2);
     default:;
    endcase
    else if(answer==3&&row==4)begin ch=at("UNKNOWN COMMAND. TRY HELP.                              ",col-2);tint=12'hfa8;end
    if(row==10)begin
     tint=12'h6ed;ch=at("HOSHI >                                                 ",col-2);
     if(col>=10&&col<10+count)begin ch=cmd[(9+count-col)*8+:8];tint=12'hfff;end
     if(col==10+count&&!tick[5])ch="_";
    end
   end
   4,5:begin
    if(row==2)begin
      ch=page==5 ? at("RIVERSIDE  /  01                                        ",col-30):
        short_song ? at("02  /  GAME EDIT                                        ",col-30):at("01  /  FULL SONG                                        ",col-30);
      tint=12'hfc9;
    end
    if(row==4)ch=page==5 ? at("WALK.HSV                                                ",col-30):
      short_song ? at("HANABI.PCM                                              ",col-30):at("FIREWORK.PCM                                            ",col-30);
    if(row==10)begin
      tint=err!=0 ? 12'hf97:12'h7ee;
      case(err)
        1:ch=at("CHECK SDHC CARD                                         ",col-30);
        2:ch=at("CHECK FAT32                                             ",col-30);
        3:ch=at("FILE NOT FOUND                                          ",col-30);
        4:ch=at("SD READ ERROR                                           ",col-30);
        5:ch=at("BAD MEDIA FORMAT                                        ",col-30);
        default:begin
          if(!run)ch=at("ENTER TO PLAY                                           ",col-30);
          else if(ended)ch=at("FINISHED  /  REPLAY                                     ",col-30);
          else if(paused)ch=at("PAUSED                                                  ",col-30);
          else if(waiting)ch=at("BUFFERING                                               ",col-30);
          else ch=at("PLAYING                                                 ",col-30);
        end
      endcase
    end
    if(row==8)begin
      if(col>=30&&col<35)ch=current_text[(34-col)*8+:8];
      if(col==36)ch="/";
      if(col>=38&&col<43)ch=end_text[(42-col)*8+:8];
    end
   end
   default:;
  endcase
 end
 reg [10:0] x1;reg [9:0] y1;


 reg [7:0] glyph1;reg [11:0] tint1;
 reg [17:0] bg9;reg [11:0] ui9,txt2;
 reg [21:0] radius;
 reg [13:0] corners;
 reg [11:0] dx,dy,hx,hy;
 reg w1,b1;
 reg [7:0] amp;
 reg spot,focus;
 reg [7:0] phase1;
 reg [1:0] dither;
 reg [11:0] paint2;
 reg [25:0] progress,threshold;
 always @(posedge clk)begin
   progress<=(ended ? duration:elapsed)*352;
   threshold<=(x-672)*duration;
 end
 reg [25:0] th2;
 always @(posedge clk)th2<=threshold;
 reg [11:0] paint;
 always @* begin
  paint=0;
  if(page==0)begin
   if(focus&&corners>=289&&corners<400)paint=12'hfed;
   else if(focus&&corners<289)paint=12'h335;
   if(hy>=79&&hy<=82&&hx<16)paint=12'hfb8;
  end
  if(w1)begin
   paint=b1?12'h112:12'h224;
   if(x1==160||x1==1119||y1==80||y1==639||y1==143||y1==592)paint=12'h557;
   if(b1)case(page)
    1:if(y1==448&&x1>219&&x1<1060)paint=12'h335;
    4,5:begin
      if(radius<24964)paint=12'h446;
      if(radius<24025)paint=radius[10]?12'h223:12'h224;
      if(radius<3900)paint=12'he75;
      if(radius<3100)paint=12'hf96;
      if(radius<100)paint=12'h112;
      if(spot)paint=12'hffe;
      if(x1>=672&&x1<1024&&x1[3:0]<11&&dy<amp)paint=y1<400?12'h7ed:12'h48a;
      if(y1>=450&&y1<455&&x1>=672&&x1<1024)paint=th2<progress?12'hfc9:12'h446;
      if(page==5&&dx<38&&dy<43&&x1+dy*2<480)paint=12'hffe;
    end
    default:;
   endcase
  end
 end
 function automatic [3:0] channel(input [5:0] c,input [1:0] d);
   channel=c[5:2]+(c[1:0]>d&&c[5:2]!=15);
 endfunction
 // Stage 2 normalizes signed distances. Products and glyph reads are stage 3.
 reg [10:0] xx;reg [9:0] yy;
 reg [10:0] glyph_addr;
 reg [11:0] tc,dx2,dy2,hx2,hy2;
 reg [6:0] ex2,ey2;
 reg spot2;
 reg [7:0] amp2;
 reg [11:0] back10,layer10,text10;
 reg [26:0] fx5,fx6,fx7,fx8,fx9;
 wire [11:0] paint9=fx9[23:12];
 wire [1:0] phase9=fx9[25:24];
 always @(posedge clk) begin
  xx<=x;yy<=y;x1<=xx;y1<=yy;
  glyph_addr<={ch[6:0],timer?y[4:1]-4'd6:y[4:1]};
  glyph1<=font[glyph_addr];
  tc<=tint;tint1<=tc;w1<=win2;b1<=body2;
  dx2<=adx;dy2<=ady;hx2<=fx;hy2<=fy;ex2<=ex;ey2<=ey;
  dx<=dx2;dy<=dy2;hx<=hx2;hy<=hy2;
  radius<=dx2*dx2+dy2*dy2;
  corners<=ex2*ex2+ey2*ey2;focus<=hx2<66&&hy2<77;
  spot2<=dist1(x,dotx)<6&&dist1(y,doty)<6;spot<=spot2;
  amp2<=run&&!paused&&!ended&&!waiting ? 4+(({8'd0,mag}*volume)>>8):3;amp<=amp2;
  paint2<=paint;
  txt2<=glyph1[7-x1[3:1]]?tint1:0;
  dither<={x1[0]^y1[0],y1[0]};
  fx5<={1'b0,dither,paint2,txt2};fx6<=fx5;fx7<=fx6;fx8<=fx7;fx9<=fx8;
  bg9<=pal[bg8];ui9<=ink[ui8];
  back10<=paint9!=0?paint9:{channel(bg9[17:12],phase9),channel(bg9[11:6],phase9),channel(bg9[5:0],phase9)};
  layer10<=ui9;text10<=fx9[11:0];
  rgb<=text10!=0?text10:layer10!=0?layer10:back10;
 end
endmodule

module media_clock(input clk,input [15:0] sec,output reg [39:0] txt);
 reg [7:0] minutes,seconds;

 always @(posedge clk)begin

   minutes<=sec[11:0]/60;seconds<=sec[11:0]%60;
   txt<={8'd48+minutes/8'd10,8'd48+minutes%8'd10,8'h3a,8'd48+seconds/8'd10,8'd48+seconds%8'd10};
 end
endmodule

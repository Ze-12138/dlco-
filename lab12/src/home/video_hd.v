// Compile as SystemVerilog (Vivado File Type: SystemVerilog, or iverilog -g2012).
// HSV2: native 1280 x 720 luma. Decode one band into the other line
// buffer while VGA scans eight rows. Every packet is independently decodable.
module video_hd(input clk,reset,frame,shown,input [10:0] x,input [9:0] y,
 input wr,input [1:0] ws,input [15:0] wa,input [7:0] data,input [1:0] slot,
 output reg [11:0] color);
 reg start;
 reg [15:0] ptr;
 reg [7:0] q[0:8],symbol;
 reg [3:0] bank;
 genvar b;
 generate for(b=0;b<9;b=b+1)begin:stream
   (* ram_style="block" *) reg [7:0] mem[0:16383];
   always @(posedge clk)begin
     if(wr&&wa[15:12]==b)mem[{ws,wa[11:0]}]<=data;
     q[b]<=mem[{slot,ptr[11:0]}];
   end
 end endgenerate
 always @(posedge clk)begin
    bank<=ptr[15:12];symbol<=bank<9?q[bank]:8'd0;
    start<=frame;
 end
 // Each DC byte carries a flag indicating AC symbols. Bits 6:4 of
 // each AC encode the zig-zag skip, with 7 escaping to an absolute index.
 function automatic signed [9:0] magnitude(input [3:0] code);
   reg signed [9:0] m;
   begin
    case(code[2:0])
     0:m=16;1:m=25;2:m=40;3:m=64;4:m=102;5:m=162;6:m=258;7:m=412;
    endcase
    magnitude=code[3] ? -m:m;
   end
 endfunction
 localparam IDLE=0,FETCH=1,MUX=2,DECODE=3,D1=4,D2=5,D3=6,STORE=7;
 reg [2:0] st;
 reg [5:0] index;
 reg [7:0] col;
 reg [6:0] band;
 reg [2:0] line;
 reg dc,escaped,more,issue;
 reg signed [9:0] weight;
 reg late;
 wire next_band=(x==1&&y[2:0]==0&&y<712);
 always @(posedge clk)begin
   issue<=0;
   if(reset||!shown)begin st<=IDLE;ptr<=0;late<=0;end
   else if(start||next_band)begin
     if(st!=IDLE)late<=1;
     if(start)ptr<=0;
     band<=start ? 0:y[9:3]+1'b1;
     col<=0;dc<=1;escaped<=0;st<=FETCH;
   end else case(st)
     FETCH:st<=MUX;
     MUX:st<=DECODE;
     DECODE:begin
       ptr<=ptr+1'b1;dc<=0;escaped<=0;issue<=1;
       st<=(escaped ? more:symbol[7])?FETCH:D1;
       if(dc)begin
         index<=0;weight<={2'b0,symbol[6:0],1'b0};
       end else if(escaped)index<=symbol[5:0];
       else begin
         weight<=magnitude(symbol[3:0]);
         if(symbol[6:4]==7)begin
           st<=FETCH;issue<=0;escaped<=1;more<=symbol[7];
         end else index<=index+symbol[6:4]+1'b1;
       end
     end
     D1:st<=D2;
     D2:st<=D3;
     D3:begin line<=0;st<=STORE;end
     STORE:begin
       line<=line+1'b1;
       if(line==7)begin
         dc<=1;col<=col+1'b1;st<=col==159?IDLE:FETCH;
       end
     end
     default:st<=IDLE;
   endcase
 end
 // Sparse inverse cosine transform. DC is in pixel units; AC basis is Q10.
 (* rom_style="distributed" *)reg [767:0] basis[0:63];
 initial $readmemb("cosines.mem",basis);
 reg [767:0] basis1;
 reg signed [9:0] gain1;
 reg init1,init2,v1,v2;
 always @(posedge clk)begin
   v1<=issue;v2<=v1;init1<=index==0;init2<=init1;
   if(issue)begin basis1<=basis[index];gain1<=weight;end
 end
 wire [511:0] pixels;
 generate for(b=0;b<64;b=b+1)begin:inverse
    reg signed [21:0] product;
    reg signed [24:0] acc;
    always @(posedge clk)begin
      if(v1)product<=$signed(basis1[12*b+:12])*gain1;
      if(v2)acc<=(init2 ? 25'sd512:acc)+product;
    end
    assign pixels[8*b+:8]=acc[24]?8'd0:|acc[23:18]?8'd255:acc[17:10];
 end endgenerate
 // Two 8-line banks, with each word holding eight horizontal pixels.
 reg [63:0] rowdata;
 reg [11:0] rowwa,rowra;
 reg store;
 (* ram_style="block" *)reg [63:0] luma[0:2559];
 reg [63:0] yword;
 reg [2:0] x1,x2;
 reg [7:0] y3,y4,y5,y6;
 always @(posedge clk)begin
   store<=st==STORE;
   rowwa<=(band[0]?1280:0)+{col,line};
   rowdata<=pixels[{line,6'b0}+:64];
   if(store)luma[rowwa]<=rowdata;
   rowra<=(y[3]?1280:0)+{x[10:3],y[2:0]};
   x1<=x[2:0];x2<=x1;yword<=luma[rowra];
   y3<=yword[{x2,3'b0}+:8];y4<=y3;y5<=y4;y6<=y5;
 end
 // Four parity banks deliver the corners of one chroma cell in parallel.
 // Center-sited interpolation is clamped at the screen boundary.
 wire [10:0] cx=x<8?0:x>1272?1264:x-8;
 wire [9:0] cy=y<8?0:y>712?704:y-8;
 wire [6:0] evenx=(cx[10:4]+1'b1)>>1;
 wire [5:0] eveny=(cy[9:4]+1'b1)>>1;
 reg [9:0] ca[0:3];
 reg [7:0] ci[0:3];
 reg [29:0] c3[0:3],c4[0:3];
 reg [1:0] sw1,sw2,sw3;
 reg [3:0] fx1,fx2,fx3,fx4,fy1,fy2,fy3,fy4,fy5;
 (* rom_style="distributed" *)reg [29:0] palette[0:255];
 initial $readmemb("chroma.mem",palette);
 always @(posedge clk)begin
   sw1<={cy[4],cx[4]};sw2<=sw1;sw3<=sw2;
   fx1<=cx[3:0];fx2<=fx1;fx3<=fx2;fx4<=fx3;
   fy1<=cy[3:0];fy2<=fy1;fy3<=fy2;fy4<=fy3;fy5<=fy4;
 end
 generate for(b=0;b<4;b=b+1)begin:uv
    (* ram_style="block" *) reg [7:0] grid[0:4095];
    always @(posedge clk)begin
      ca[b]<=(b>=2?cy[9:5]:eveny)*40+((b%2)?cx[10:5]:evenx);
      if(wr&&wa[15:12]==9&&wa[11:10]==b)grid[{ws,wa[9:0]}]<=data;
      ci[b]<=grid[{slot,ca[b]}];
      c3[b]<=palette[ci[b]];
      c4[b]<=c3[sw3^b];
    end
 end endgenerate
 // Same ordered threshold for R,G,B avoids false color on fine gray lines.
 function automatic [3:0] dither(input [1:0] xx,yy);
    dither={xx[0]^yy[0],yy[0],xx[1]^yy[1],yy[1]};
 endfunction
 reg [31:0] thresholds;
 reg [11:0] p9,p10;
 wire [11:0] p8;
 always @(posedge clk)begin
   thresholds<={thresholds[27:0],dither(x[1:0],y[1:0])};
   p9<=p8;p10<=p9;color<=p10;
 end
 generate for(b=0;b<3;b=b+1)begin:rgb
   wire signed [9:0] a=c4[0][b*10+:10],c=c4[1][b*10+:10],d=c4[2][b*10+:10],e=c4[3][b*10+:10];
   reg signed [14:0] u,v;
   reg signed [19:0] interp;
   reg signed [11:0] component;
   reg [12:0] scaled;
   wire [7:0] sat=component[11]?0:|component[10:8]?255:component[7:0];
   always @(posedge clk)begin
     u<=a*15'sd16+(c-a)*$signed({1'b0,fx4});
     v<=d*15'sd16+(e-d)*$signed({1'b0,fx4});
     interp<=20'sd128+u*20'sd16+(v-u)*$signed({1'b0,fy5});
     component<=$signed({1'b0,y6})+(interp>>>8);
     scaled<=sat*15+8+{thresholds[27:24],4'b0};
   end
   assign p8[8-4*b+:4]=scaled[12]?4'hf:scaled[11:8];
 end endgenerate
endmodule

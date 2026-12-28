// Compile as SystemVerilog (Vivado File Type: SystemVerilog, or iverilog -g2012).
// Read-only FAT32, 512-byte sectors. Both superfloppy and MBR layouts.
// The consumer reserves a whole sector before req. Data is tentative
// until commit; no buffer is published before its last CRC succeeds.
module sd_files(
 input clk,reset,video,short_song,online,fail,take,done,room,
 input [8:0] pos,input [7:0] rx,
 output reg req,output reg [31:0] lba,
 output wire payload,commit,final_block,output reg [2:0] err,
 output reg [31:0] duration);
 localparam INIT=0,ISSUE=1,READ=2,PARSE=3,VOLUME=4,CHECK=5,LOCATE=6,DIR=7,LINK=8,HEAD=9,NEXT=10,ENDOFFILE=11,ERROR=12;
 localparam BOOT=0,ROOT=1,FAT=2,HEADER=3,STREAM=4;
 reg [3:0] state;
 reg [2:0] kind,after_link;
 reg [31:0] origin,limit,fat0,fatsz,data0,base,sectors_left,bytes;
 reg [27:0] cluster,link;
 reg [7:0] spc,offset;
 reg [6:0] roots;
 reg [3:0] shift;
 reg [31:0] sec_total;
 reg [7:0] meta[0:63];
 reg [15:0] signature;
 reg [31:0] part,partsize,partbuf;
 reg fatpart;
 reg [247:0] entry;
 reg found,eod;
 reg [27:0] fileid;
 reg [31:0] filesize;
 wire [87:0] target=video ? "WALK    HSV" : short_song ? "HANABI  PCM" : "FIREWORKPCM";
 // entry[7:0] is the last byte shifted in.
 wire [31:0] field0={meta[3],meta[2],meta[1],meta[0]};
 wire [31:0] field1={meta[7],meta[6],meta[5],meta[4]};
 wire [31:0] field2={meta[11],meta[10],meta[9],meta[8]};
 wire [31:0] field3={meta[15],meta[14],meta[13],meta[12]};
 wire [15:0] reserved={meta[15],meta[14]};
 wire [31:0] sz={meta[39],meta[38],meta[37],meta[36]};
 wire [31:0] total={meta[35],meta[34],meta[33],meta[32]};
 wire [31:0] rootid={meta[47],meta[46],meta[45],meta[44]};
 wire valid_bpb=meta[11]==0&&meta[12]==2&&reserved!=0&&(meta[16]==1||meta[16]==2)
            &&{meta[17],meta[18],meta[22],meta[23]}==0&&sz!=0&&total!=0
            &&meta[13]!=0&&((meta[13]&(meta[13]-1'b1))==0);
 wire [32:0] relative=({5'd0,cluster}-2'd2)<<shift;
 wire [31:0] fatindex={11'b0,cluster[27:7]};
 wire [31:0] block=base+offset;
 assign payload=kind==STREAM&&state==READ&&take;
 assign commit=kind==STREAM&&state==READ&&done;
 assign final_block=sectors_left==1;
 always @(posedge clk)begin
   if(req||reset)begin
      found<=0;eod<=0;part<=0;partsize<=0;fatpart<=0;
   end else if(take)begin
     if(pos<64)meta[pos[5:0]]<=rx;
     if(pos>=510)signature<={rx,signature[15:8]};
     if(pos>=446&&pos<=509&&part==0)case(pos[3:0])
       2:fatpart<=rx==11||rx==12;
       6,7,8,9:partbuf<={rx,partbuf[31:8]};
       10,11,12,13:begin
         partsize<={rx,partsize[31:8]};
         if(pos[3:0]==13&&fatpart)part<=partbuf;
       end
       default:;
     endcase
     entry<={entry[239:0],rx};
     if(&pos[4:0]&&!found&&!eod)begin
       if(entry[247:240]==0)eod<=1;
       else if(entry[247:160]==target&&!(entry[159:152]&8'h18))begin
         found<=1;fileid<={entry[75:72],entry[87:80],entry[31:24],entry[39:32]};
         filesize<={rx,entry[7:0],entry[15:8],entry[23:16]};
       end
     end
     if(pos[8:2]==cluster[6:0]&&pos[1:0]==3)
       link<={rx[3:0],entry[7:0],entry[15:8],entry[23:16]};
   end
 end
 task automatic fault(input [2:0] reason);
   begin err<=reason;state<=ERROR;end
 endtask
 task automatic fetch(input [2:0] k,input [31:0] addr);
   begin lba<=addr;kind<=k;state<=ISSUE;end
 endtask
 task automatic follow(input [2:0] k);
   begin after_link<=k;fetch(FAT,fat0+fatindex);end
 endtask
 always @(posedge clk)begin
   req<=0;
   if(reset)begin
     state<=INIT;kind<=BOOT;origin<=0;limit<=32'hffffffff;err<=0;
     roots<=0;duration<=0;cluster<=0;sectors_left<=0;offset<=0;
   end else if(fail)fault(online ? 4:1);
   else case(state)
     INIT:if(online)fetch(BOOT,0);
     ISSUE:if(kind!=STREAM||room)begin req<=1;state<=READ;end
     READ:if(done)case(kind)
       BOOT:state<=PARSE;
       ROOT:state<=DIR;
       FAT:state<=LINK;
       HEADER:state<=HEAD;
       STREAM:begin
         sectors_left<=sectors_left-1'b1;
         state<=final_block ? ENDOFFILE:NEXT;
       end
       default:fault(2);
     endcase
     PARSE:begin
       if(signature!=16'haa55)fault(2);
       else if(valid_bpb)begin
         fat0<=origin+reserved;fatsz<=sz;spc<=meta[13];sec_total<=total;
         case(meta[13])
           1:shift<=0;2:shift<=1;4:shift<=2;8:shift<=3;
           16:shift<=4;32:shift<=5;64:shift<=6;default:shift<=7;
         endcase
         cluster<=rootid[27:0];kind<=ROOT;state<=VOLUME;
         if(total>limit||total>~origin||rootid[31:28]!=0||sz[31:26]!=0)fault(2);
       end else if(origin==0&&part!=0&&partsize!=0)begin
         origin<=part;limit<=partsize;fetch(BOOT,part);
       end else fault(2);
     end
     VOLUME:begin
       data0<=fat0+(meta[16]==2 ? (fatsz<<1):fatsz);
       state<=CHECK;
     end
     CHECK:if(data0<fat0||fat0<origin||data0>=origin+sec_total)fault(2);else state<=LOCATE;
     LOCATE:begin
       offset<=0;base<=data0+relative[31:0];
       if(cluster<2||cluster>=28'hffffff0||fatindex>=fatsz||
          ((cluster-2)>> (32-shift))!=0||relative+spc>{1'b0,sec_total}-(data0-origin))fault(2);
       else fetch(kind,data0+relative[31:0]);
     end
     DIR:begin
       if(found)begin
         cluster<=fileid;bytes<=filesize;kind<=HEADER;state<=LOCATE;
       end else if(eod)fault(3);
       else if(offset+1<spc)begin offset<=offset+1'b1;fetch(ROOT,block+1);end
       else if(&roots)fault(3);
       else begin roots<=roots+1'b1;follow(ROOT);end
     end
     LINK:if(link>=28'hffffff8&&after_link==ROOT)fault(3);
          else begin cluster<=link;kind<=after_link;state<=LOCATE;end
     HEAD:begin
       if(bytes[8:0]!=0||{9'b0,bytes[31:9]}!=field3+1||field3==0||
          field3>=8388607||field1!=24000||field2==0)fault(5);
       else if(video ? (field0!=32'h32565348||field2>100000||field3!=field2*84) :
                (field0!=32'h31424e48||field2>3600000||field3<((field2*48+511)>>9)))fault(5);
       else begin duration<=field2;sectors_left<=field3;state<=NEXT;end
     end
     NEXT:if(offset+1<spc)begin offset<=offset+1'b1;fetch(STREAM,block+1);end
          else follow(STREAM);
     ENDOFFILE,ERROR:;
     default:fault(2);
   endcase
 end
endmodule

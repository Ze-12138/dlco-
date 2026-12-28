// Single-clock SDHC SPI host. Raw byte mode is for initialization only.
// CMD17 transfers autonomously. A sector becomes audible only after CRC16.
// MMIO byte offsets: 0 byte, 4 metadata LBA, 8 PCM LBA, 12 status,
// 16 flush, 0x400-0x5ff read-only metadata window.
module sd_stream(
    input wire clk,rst,wr,
    input wire [10:0] addr, input wire [31:0] data,
    output wire [31:0] rdata,
    output reg cs_n,sck,mosi,input wire miso,
    input wire pop,output reg signed [15:0] sample,
    output wire fault, output wire buffered, output wire [13:0] used
);
    (* ASYNC_REG="TRUE" *) reg [1:0] di;
    always @(posedge clk) di<={di[0],miso};
    reg [7:0] tx,rx;
    reg [5:0] divider;
    reg [2:0] bitno;
    reg active,slow,done;
    reg [3:0] state;
    localparam IDLE=0,RAW=1,CMD=2,R1=3,TOKEN=4,READ=5,HI=6,LO=7,ENDCLK=8;
    reg [47:0] packet;
    reg [2:0] cmd_bytes;
    reg [16:0] waited;
    reg [8:0] pos;
    reg [15:0] crc;
    reg [7:0] hi_crc;
    reg pcm,err,starved;
    reg [13:0] wp,rp;
    assign used=wp-rp;
    wire busy=(state!=IDLE);
    assign fault=err || starved;
    assign buffered=(used!=0);
    wire flush=wr && addr==16;
    (* ram_style="block" *) reg [15:0] fifo[0:8191];
    (* ram_style="distributed" *) reg [31:0] meta[0:127];
    reg [23:0] pack_bytes;
    wire [12:0] wa={wp[12:8],pos[8:1]};
    always @(posedge clk) begin
        sample<=fifo[rp[12:0]];
        if(done && state==READ && pcm && pos[0]) fifo[wa]<={rx,pack_bytes[23:16]};
        if(done && state==READ && !pcm && pos[1:0]==3) meta[pos[8:2]]<={rx,pack_bytes};
    end
    assign rdata=addr[10] ? meta[addr[8:2]] :
                addr==0 ? {busy,23'b0,rx} : {busy,err,starved,15'd0,used};
    wire launch=wr && !busy && (addr==0 || addr==4 || addr==8);
    // A byte is sampled MSB first on rising edges. Between bytes SCK idles low.
    always @(posedge clk) begin
        done<=0;
        if(rst || flush) begin
            active<=0; sck<=0; mosi<=1; rx<=8'hff; slow<=1;
        end else if(!active) begin
            if((busy && !done) || launch) begin
                active<=1; bitno<=7; divider<=0; sck<=0;
                if(launch && addr==0) begin
                    slow<=data[9]; tx<=data[7:0]; mosi<=data[7];
                end else if(launch) begin
                    slow<=0; tx<=8'h51; mosi<=0;
                end else begin
                    tx<=state==CMD ? packet[47:40] : 8'hff;
                    mosi<=state==CMD ? packet[47] : 1'b1;
                end
            end
        end else if(divider==(slow ? 6'd49 : 6'd3)) begin
            divider<=0; sck<=~sck;
            if(!sck) rx<={rx[6:0],di[1]};
            else if(bitno!=0) begin
                tx<={tx[6:0],1'b1}; mosi<=tx[6]; bitno<=bitno-1'b1;
            end else begin
                active<=0; done<=1; mosi<=1;
            end
        end else divider<=divider+1'b1;
    end
    function [15:0] next_crc(input [15:0] c,input [7:0] value);
        integer j; reg [15:0] v;
        begin
            v=c^{value,8'b0};
            for(j=0;j<8;j=j+1) v=(v<<1)^(v[15] ? 16'h1021 : 16'd0);
            next_crc=v;
        end
    endfunction
    always @(posedge clk) begin
        if(rst || flush) begin
            state<=IDLE; cs_n<=1; err<=0; starved<=0; wp<=0; rp<=0;
        end else begin
            if(pop) begin
                if(used!=0) rp<=rp+1'b1;
                else starved<=1;
            end
            if(launch) begin
                if(addr==0) begin cs_n<=data[8]; state<=RAW; end
                else begin
                    cs_n<=0; pcm<=addr==8; cmd_bytes<=5;
                    packet<={8'h51,data,8'hff}; state<=CMD;
                    waited<=0; crc<=0; pos<=0;
                    if(addr==8 && used>7936) begin
                        err<=1; state<=ENDCLK; cs_n<=1;
                    end
                end
            end else if(done) case(state)
                RAW: state<=IDLE;
                CMD: begin
                    packet<={packet[39:0],8'hff};
                    cmd_bytes<=cmd_bytes-1'b1;
                    if(cmd_bytes==0) state<=R1;
                end
                R1,TOKEN: begin
                    waited<=waited+1'b1;
                    if(state==R1 && rx==0) begin state<=TOKEN; waited<=0; end
                    else if(state==TOKEN && rx==8'hfe) state<=READ;
                    else if(rx!=8'hff || (state==R1 && waited==15) || &waited) begin
                        state<=ENDCLK; cs_n<=1; err<=1;
                    end
                end
                READ: begin
                    pack_bytes<={rx,pack_bytes[23:8]};
                    crc<=next_crc(crc,rx);
                    pos<=pos+1'b1;
                    if(pos==511) state<=HI;
                end
                HI: begin hi_crc<=rx; state<=LO; end
                LO: begin
                    if({hi_crc,rx}!=crc) err<=1;
                    else if(pcm) wp<=wp+14'd256;
                    cs_n<=1; state<=ENDCLK;
                end
                default: state<=IDLE;
            endcase
        end
    end
endmodule

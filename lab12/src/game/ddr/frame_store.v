// Two RGB565 scenes at 0 and 0x200000. Stride 2048 bytes keeps each
// group of four 50-beat bursts within a single AXI 4 KiB boundary.
module frame_store(
    input wire ui, reset_ui, calib, pixel, rst, valid, vs, dim,
    input wire [9:0] x,y,
    output wire [15:0] bg,
    output wire loaded,output reg underrun,
    output wire [26:0] awaddr,araddr,
    output wire [63:0] wdata,
    output reg awvalid,wvalid,arvalid,
    output wire bready,rready,
    input wire awready,wready,bvalid,arready,rvalid,rlast,
    input wire [1:0] bresp,rresp,
    input wire [63:0] rdata,
    output wire [7:0] arlen,
    input wire cpu_wr, input wire [2:0] cpu_index,
    input wire [31:0] cpu_data, output reg [31:0] cpu_out);
    localparam INIT=0, FETCH=1, WRITE=2, RESP=3, IDLE=4, ADDR=5, READ=6, LATCH=7;
    localparam CP_WRITE=8, CP_RESP=9, CP_ADDR=10, CP_READ=11, CP_DISPATCH=12, MIX=13;
    reg [3:0] state;

    // 40 MHz register port. One outstanding 64-bit operation. Four-phase
    // request/ack keeps all bundled data stable through the CDC handshake.
    reg [31:0] slot;
    reg [63:0] staging;
    reg cpu_req,cpu_ack,done,failed;
    reg [77:0] cmd_bus,cmd_ui;
    reg [64:0] return_ui,return_cpu;
    (* ASYNC_REG="TRUE" *) reg [2:0] cpu_req_sync,cpu_ack_sync;
    wire busy=cpu_req || cpu_ack_sync[2];
    always @* begin
        case(cpu_index)
            0: cpu_out=slot;
            1: cpu_out=staging[31:0];
            2: cpu_out=staging[63:32];
            3: cpu_out={26'b0,underrun,1'b1,loaded,failed,done,busy};
            4: cpu_out=return_cpu[31:0];
            5: cpu_out=return_cpu[63:32];
            default: cpu_out=0;
        endcase
    end
    always @(posedge pixel) begin
        if(rst) begin
            slot<=0; staging<=0; cmd_bus<=0; cpu_req<=0; cpu_ack_sync<=0;
            done<=0; failed<=0; return_cpu<=0;
        end else begin
            cpu_ack_sync<={cpu_ack_sync[1:0],cpu_ack};
            if(cpu_req && !loaded) begin
                cpu_req<=0; done<=1; failed<=1;
            end else if(cpu_req && cpu_ack_sync[2]) begin
                return_cpu<=return_ui; failed<=return_ui[64];
                cpu_req<=0; done<=1;
            end
            if(cpu_wr && !busy) case(cpu_index)
                0: slot<=cpu_data;
                1: staging[31:0]<=cpu_data;
                2: staging[63:32]<=cpu_data;
                3: if(cpu_data[0]) begin
                    if(!loaded || |slot[31:13]) begin
                        done<=1; failed<=1;
                    end else begin
                        cmd_bus<={cpu_data[1],slot[12:0],staging};
                        cpu_req<=1; done<=0; failed<=0;
                    end
                end
                default: ;
            endcase
        end
    end
    reg bank, filled, fault;
    reg [9:0] row;
    reg [7:0] col;
    reg [5:0] beat;
    reg ack,request;
    reg [10:0] ticket;
    (* ASYNC_REG="TRUE" *) reg [2:0] req_sync,ack_sync;
    (* ASYNC_REG="TRUE" *) reg [1:0] filled_sync, fault_sync;
    wire [14:0] texaddr=row[9:2]*200+col;
    wire [63:0] decoded;
    cover_rom #(.PIPE(1)) source(ui,texaddr,2'b0,row[1:0],bank,decoded);
    reg [63:0] word;
    // Physical 0x00400000..0x0040ffff is the only CPU-accessible range.
    // An entire VGA line has priority; do not preempt accepted AXI traffic.
    wire cpu_owner=state>=CP_WRITE && state<=CP_DISPATCH;
    assign awaddr=cpu_owner ? {11'h040,cmd_ui[76:64],3'b000} : {5'b0,bank,row,col,3'b000};
    assign arlen=cpu_owner ? 8'd0 : 8'd49;
    assign araddr=awaddr;
    assign wdata=cpu_owner ? cmd_ui[63:0] : word;
    assign bready=state==RESP || state==CP_RESP;
    assign rready=state==READ || state==CP_READ;
    assign loaded=filled_sync[1];
    (* ram_style="block" *) reg [63:0] lines[0:511];
    reg [63:0] q;
    reg [1:0] which;
    always @(posedge ui)
        if(rvalid && state==READ) lines[{row[0],col}]<=rdata;
    always @(posedge pixel) begin
        q<=lines[{y[0],x[9:2]}];
        which<=x[1:0];
    end
    wire [15:0] texel=q[{which,4'b0}+:16];
    reg active,vs_d;
    assign bg=active ? texel : 16'h1084;

    // A bundled-data toggle handshake. Ticket is stable from request
    // until ack; never overwrite a request if DDR misses a line deadline.
    always @(posedge pixel) begin
        if(rst) begin
            ack_sync<=0; filled_sync<=0; fault_sync<=0; vs_d<=0;
            active<=0; underrun<=0; request<=0; ticket<=0;
        end else begin
            vs_d<=vs;
            ack_sync<={ack_sync[1:0],ack};
            filled_sync<={filled_sync[0],filled};
            fault_sync<={fault_sync[0],fault};
            if(fault_sync[1]) underrun<=1;
            if(!loaded) active<=0;
            else if((vs_d && !vs) || (active && valid && x==0)) begin
                if(request!=ack_sync[2]) begin
                    underrun<=1; active<=0;
                end else if(!valid || y<599) begin
                    ticket<={dim,valid ? y+10'd1 : 10'd0};
                    request<=~request;
                    active<=1;
                end
            end
        end
    end

    always @(posedge ui) begin
        if(reset_ui || !calib) begin
            cpu_ack<=0; cpu_req_sync<=0; cmd_ui<=0; return_ui<=0;
            state<=INIT; req_sync<=0; ack<=0; bank<=0; filled<=0; fault<=0;
            awvalid<=0; wvalid<=0; arvalid<=0; col<=0; row<=0; beat<=0;
        end else begin
            req_sync<={req_sync[1:0],request};
            cpu_req_sync<={cpu_req_sync[1:0],cpu_req};
            if(!cpu_req_sync[2]) cpu_ack<=0;
            case(state)
                INIT: state<=FETCH;
                FETCH: state<=MIX;
                MIX: state<=LATCH;
                LATCH: begin
                    word<=decoded;
                    awvalid<=1; wvalid<=1; state<=WRITE;
                end
                WRITE: begin
                    if(awready) awvalid<=0;
                    if(wready) wvalid<=0;
                    if((!awvalid || awready) && (!wvalid || wready)) state<=RESP;
                end
                RESP: if(bvalid) begin
                    if(bresp!=0) fault<=1;
                    state<=FETCH;
                    if(col!=199) col<=col+1;
                    else begin
                        col<=0;
                        if(row!=599) row<=row+1;
                        else begin
                            row<=0; bank<=1;
                            if(bank) begin filled<=1; state<=IDLE; end
                        end
                    end
                end
                IDLE: if(req_sync[2]!=ack) begin
                    {bank,row}<=ticket; col<=0; beat<=0;
                    state<=ADDR; arvalid<=1;
                end else if(cpu_req_sync[2] && !cpu_ack) begin
                    cmd_ui<=cmd_bus; state<=CP_DISPATCH;
                end
                CP_DISPATCH: begin
                    return_ui<=0;
                    if(cmd_ui[77]) begin awvalid<=1; wvalid<=1; state<=CP_WRITE; end
                    else begin arvalid<=1; state<=CP_ADDR; end
                end
                CP_WRITE: begin
                    if(awready) awvalid<=0;
                    if(wready) wvalid<=0;
                    if((!awvalid || awready) && (!wvalid || wready)) state<=CP_RESP;
                end
                CP_RESP: if(bvalid) begin
                    return_ui<={bresp!=0,64'b0}; cpu_ack<=1; state<=IDLE;
                end
                CP_ADDR: if(arready) begin arvalid<=0; state<=CP_READ; end
                CP_READ: if(rvalid) begin
                    return_ui<={return_ui[64] || rresp!=0 || !rlast,rdata};
                    if(rlast) begin cpu_ack<=1; state<=IDLE; end
                end
                ADDR: if(arready) begin arvalid<=0; state<=READ; end
                READ: if(rvalid) begin
                    if(rresp!=0 || rlast!=(beat==49)) fault<=1;
                    col<=col+1;
                    beat<=beat+1;
                    if(rlast) begin
                        beat<=0;
                        if(col==199) begin ack<=req_sync[2]; state<=IDLE; end
                        else begin arvalid<=1; state<=ADDR; end
                    end
                end
            endcase
        end
    end
endmodule

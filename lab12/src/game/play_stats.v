// 40 MHz domain only. Read-only monitor and a nonblocking, late frame request.
module play_stats #(
    parameter FRAME=663168, LEAD=120000, SECOND=40000000
)(
    input wire clk,rst,vs,start,running,paused,pending,wr,
    input wire [10:0] addr,
    input wire [31:0] data,song_ms,
    input wire [13:0] level,
    input wire pcm_on,pop,video_fault,key_pop,
    input wire [31:0] key_age,
    output reg [31:0] result
);
    reg last_vs,locked,armed,in_play,started,ready;
    reg [19:0] phase,elapsed,peak;
    reg [25:0] window;
    reg [7:0] delivered,fps;
    reg [15:0] missed,low,empty_count,queue_peak;
    reg [31:0] stamp,ready_stamp;
    reg [15:0] age;
    wire boundary=vs && !last_vs;
    wire present=pending && ready && in_play;
    wire defer_scene=armed && locked && phase<FRAME-LEAD && running && !paused;
    always @(posedge clk) begin
        last_vs<=vs;
        if(rst) begin locked<=0; phase<=0; last_vs<=0; end
        else if(boundary) begin locked<=1; phase<=0; end
        else if(phase<FRAME) phase<=phase+1'b1;
        if(rst || start) begin
            armed<=0; in_play<=0; started<=0; ready<=0;
            elapsed<=0; peak<=0; missed<=0; age<=0;
            stamp<=0; ready_stamp<=0;
            window<=0; fps<=0; delivered<=0;
            low<=0; empty_count<=0; queue_peak<=0;
        end else begin
            if(wr && !pending && addr==1) begin
                stamp<=song_ms; started<=1; elapsed<=0;
            end else if(started && !(&elapsed)) elapsed<=elapsed+1'b1;
            if(wr && !pending && addr==4) in_play<=data==1;
            if(wr && !pending && addr==0) begin
                started<=0; ready<=started; ready_stamp<=stamp;
                if(started && running && in_play && !paused && elapsed>peak) peak<=elapsed;
            end
            if(!running || paused) begin
                armed<=0; window<=0; delivered<=0;
            end else begin
                if(boundary) begin
                    if(present) begin
                        armed<=1;
                        age<=song_ms-ready_stamp;
                    end else if(armed && !pending && !(&missed)) missed<=missed+1'b1;
                    if(pending) ready<=0;
                end
                if(window==SECOND-1) begin
                    fps<=delivered+(boundary && present);
                    delivered<=0; window<=0;
                end else begin
                    window<=window+1'b1;
                    if(boundary && present && !(&delivered)) delivered<=delivered+1'b1;
                end
                if(pcm_on && (!low[15] || level<low[13:0])) low<={2'b10,level};
                if(pop && level==0 && !(&empty_count)) empty_count<=empty_count+1'b1;
                if(key_pop && key_age>queue_peak)
                    queue_peak<=|key_age[31:16] ? 16'hffff : key_age[15:0];
            end
        end
    end
    // GFX word addresses 64..69, disjoint from stage[0:63] and HUD.
    always @* case(addr[2:0])
        0: result={missed,8'b0,fps};
        1: result={12'b0,peak};
        2: result={low,2'b0,level};
        3: result={queue_peak,empty_count};
        4: result={31'b0,defer_scene};
        5: result={15'b0,video_fault,age};
        default: result=0;
    endcase
endmodule

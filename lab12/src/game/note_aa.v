// Local-space bilinear filter for the playfield only. Raster pixels are
// independent: all four samples see the SAME background at this VGA pixel.
// The 4-bit fractions select one of 16 phases on each axis. Latency 3 clocks.
module note_aa (
    input wire clk,
    input wire [3:0] fx,fy,
    input wire [11:0] c00,c10,c01,c11,
    output wire [11:0] rgb
);
    reg [11:0] a,b,c,d;
    reg [3:0] u,v,v2;
    always @(posedge clk) begin
        a<=c00; b<=c10; c<=c01; d<=c11;
        u<=fx; v<=fy; v2<=v;
    end
    genvar ch;
    generate for(ch=0;ch<3;ch=ch+1) begin: channel
        // Maximum horizontal sum is 15*16, vertical sum is 15*256.
        // Round once (after both dimensions) to avoid a dark bias.
        reg [7:0] top,bottom;
        wire [4:0] inv_u=5'd16-u;
        wire [4:0] inv_v=5'd16-v2;
        wire [11:0] sum=top*inv_v + bottom*v2 + 12'd128;
        reg [3:0] level;
        always @(posedge clk) begin
            top<=a[ch*4+:4]*inv_u + b[ch*4+:4]*u;
            bottom<=c[ch*4+:4]*inv_u + d[ch*4+:4]*u;
            level<=sum[11:8];
        end
        assign rgb[ch*4+:4]=level;
    end endgenerate
endmodule

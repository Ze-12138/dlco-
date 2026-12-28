`timescale 1ns/1ps
// Replay actual CPU-written character RAM through the VGA datapath.
// Cursor blink is off in this first frame.
module tb_terminal;
    reg clk=0,rst=1;
    always #12.5 clk=~clk;
    wire [9:0] x,y;
    wire hs,vs,valid,ho,vo;
    wire [11:0] rgb;
    vga_ctrl timing(clk,rst,12'b0,x,y,hs,vs,valid,,,);
    char_disp display(.pclk(clk),.rst(rst),
        .h_addr(x>80 && x<=720 ? x-10'd80 : 10'd0),.v_addr(y[8:0]-9'd60),
        .hsync(hs),.vsync(vs),.valid(valid && x>80 && x<=720 && y>=60 && y<540),
        .cursor_row(5'd0),.cursor_col(7'd0),.top_row(5'd0),
        .wclk(clk),.we(1'b0),.waddr(12'd0),.wdata(8'd0),
        .vga_hs(ho),.vga_vs(vo),.vga_data(rgb));
    reg [1:0] active,h,v;
    always @(posedge clk) begin
        active<={active[0],valid}; h<={h[0],hs}; v<={v[0],vs};
    end
    integer f,n=0,lit=0;
    reg [255:0] src,dest;
    initial begin
        if(!$value$plusargs("in=%s",src) || !$value$plusargs("out=%s",dest)) $fatal(1,"need files");
        repeat(5) @(negedge clk);
        $readmemh(src,display.u_text_mem.mem);
        f=$fopen(dest,"wb");
        if(!f) $fatal(1,"open");
        rst=0;
        repeat(2) @(negedge clk);
        repeat(663168) begin
            if(h[1]!==ho || v[1]!==vo) $fatal(1,"sync skew");
            if(active[1]) begin
                if(^rgb===1'bx) $fatal(1,"unknown pixel");
                if(rgb==12'h0f0) lit=lit+1;
                $fwrite(f,"%c%c%c",{2{rgb[11:8]}},{2{rgb[7:4]}},{2{rgb[3:0]}});
                n=n+1;
            end
            @(negedge clk);
        end
        $fclose(f);
        if(n!=480000 || lit<1000) $fatal(1,"empty frame");
        $display("TERMINAL PASS %s %d pixels, %d ink",src,n,lit);
        $finish;
    end
endmodule

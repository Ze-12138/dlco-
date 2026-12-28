// VESA 800x600, 40 MHz, positive sync. h_addr is 1-based for char_disp.
module vga_ctrl(input wire pclk,reset,input wire [11:0] vga_data,
    output wire [9:0] h_addr, v_addr,output wire hsync,vsync,valid,
    output wire [3:0] vga_r,vga_g,vga_b);
    reg [10:0] x_cnt;
    reg [9:0] y_cnt;
    always @(posedge pclk) begin
        if(reset) begin x_cnt<=0; y_cnt<=0; end
        else if(x_cnt==1055) begin
            x_cnt<=0;
            y_cnt<=y_cnt==627 ? 0 : y_cnt+1;
        end else x_cnt<=x_cnt+1;
    end
    assign hsync=x_cnt<128;
    assign vsync=y_cnt<4;
    assign valid=x_cnt>=216 && x_cnt<1016 && y_cnt>=27 && y_cnt<627;
    assign h_addr=valid ? x_cnt-215 : 0;
    assign v_addr=valid ? y_cnt-27 : 0;
    assign {vga_r,vga_g,vga_b}=valid ? vga_data : 12'b0;
endmodule

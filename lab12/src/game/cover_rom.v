// One synchronous lookup decodes four RGB565 texels. The low word is
// also usable as a single pixel for the BRAM-only build.
module cover_rom #(parameter INIT_FILE="sky.mem", parameter WORDS=30000, parameter PIPE=0)(input wire clk,input wire [14:0] addr,input wire [1:0] x,y,
                 input wire dim, output wire [63:0] pixels);
    (* rom_style="block" *) reg [63:0] rom[0:WORDS-1];
    initial $readmemh(INIT_FILE,rom);
    reg [63:0] block;
    reg [1:0] row,sub;
    reg night;
    always @(posedge clk) begin
        block<=rom[addr]; row<=y; sub<=x; night<=dim;
    end
    wire [7:0] codes=block[32+row*8+:8];
    function [7:0] mix4(input [5:0] a,b,input [1:0] code);
        reg [7:0] t;
        begin
            case(code)
                0:t={a,2'b00};
                1:t=3*a+b;
                2:t=a+3*b;
                3:t={b,2'b00};
            endcase
            // Use 3/4 exposure for bank 1; the pixel pipeline applies
            // the remaining gain before the final DAC quantization.
            mix4=t;
        end
    endfunction
    function [5:0] tone(input [7:0] t,input dimmer);
        tone=dimmer ? ((3*t+8)>>4) : ((t+2)>>2);
    endfunction
    genvar j;
    generate for(j=0;j<4;j=j+1) begin: pixel
        wire [1:0] idx=sub+j;
        wire [1:0] c=codes[{idx,1'b0}+:2];
        wire [7:0] r0=mix4({1'b0,block[15:11]},{1'b0,block[31:27]},c);
        wire [7:0] g0=mix4(block[10:5],block[26:21],c);
        wire [7:0] b0=mix4({1'b0,block[4:0]},{1'b0,block[20:16]},c);
        // Delay exposure and all unrounded interpolants together in DDR mode.
        reg [24:0] mid;
        always @(posedge clk) mid<={night,r0,g0,b0};
        wire [24:0] v=PIPE ? mid : {night,r0,g0,b0};
        wire [5:0] red=tone(v[23:16],v[24]);
        wire [5:0] green=tone(v[15:8],v[24]);
        wire [5:0] blue=tone(v[7:0],v[24]);
        assign pixels[j*16+:16]={red[4:0],green,blue[4:0]};
    end endgenerate
endmodule

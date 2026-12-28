// 40 Hz lighting score, indexed by the synth's 48 kHz sample-derived time.
// No second music clock, no SD traffic, no CPU changes.
module concert_lights(
    input clk,rst,mode,run,paused,start,input [2:0] part,
    input [31:0] song_ms,score,input [14:0] hits,input [1:0] switches,
    input [15:0] debug_led,
    input [15:0] ruler_lamps,
    input [3:0] ruler_level,
    input [15:0] burst_lamps,
    input [3:0] burst_level,
    input [23:0] burst_rgb,
    output reg [15:0] lamps,output reg [5:0] rgb,
    output wire [31:0] display,output wire [7:0] blank);
    (* ASYNC_REG="TRUE" *) reg [1:0] sync0,sw;
    always @(posedge clk)begin sync0<=switches;sw<=sync0;end
    reg [12:0] base;
    // start_word() encodes the same five sections as sw/game.c, in bits 5:3.
    always @(posedge clk)begin
        if(rst)base<=0;
        else if(start)case(part)
            1:base<=2240;    // 56000 ms
            2:base<=4640;    // 116000 ms
            3:base<=5376;    // 134400 ms
            4:base<=6240;    // 156000 ms
            default:base<=0;
        endcase
    end

    // 25*41943 = 2^20 - 1. For 0..199379, truncation is exactly floor(ms/25).
    reg [17:0] next_ms;
    reg [33:0] product;
    reg [13:0] tick;
    reg [17:0] code;
    (* rom_style="block" *) reg [17:0] schedule[0:8191];
    (* rom_style="block" *) reg [63:0] rows[0:511];
    (* rom_style="block" *) reg [23:0] colours[0:511];
    initial begin
        $readmemh("concert_index.mem",schedule);
        $readmemh("concert_row.mem",rows);
        $readmemh("concert_rgb.mem",colours);
    end
    reg [63:0] row;
    reg [23:0] tint;
    reg [4:0] live;
    always @(posedge clk)begin
        next_ms<=song_ms>=199380 ? 18'd199381:song_ms[17:0]+1'b1;
        product<=next_ms*16'd41943;
        tick<=product[33:20]+base;
        code<=schedule[tick>=7976 ? 13'd8191:tick[12:0]];
        row<=rows[code[8:0]];
        tint<=colours[code[17:9]];
        if(rst || !mode || !run || start)live<=0;
        else live<={live[3:0],1'b1};
    end

    // PWM carrier 40MHz/65536. Keep each RGB channel below 12% duty.
    // A hit only accents its lane for 75 ms, leaving the other voices visible.
    reg [15:0] phase;
    reg [21:0] flash[0:4];
    wire [4:0] strike=hits[4:0]|hits[9:5]|hits[14:10];
    wire [15:0] lit;
    wire [15:0] ruler_lit;
    wire [5:0] colour;
    wire [5:0] burst_pulse;
    wire [15:0] burst_lit;
    integer n;
    always @(posedge clk)begin
        phase<=rst ? 0:phase+1'b1;
        for(n=0;n<5;n=n+1)begin
            if(rst || !mode || !run || start)flash[n]<=0;
            else if(!paused)begin
                if(strike[n])flash[n]<=3000000;
                else if(flash[n]!=0)flash[n]<=flash[n]-1'b1;
            end
        end
    end
    genvar j;
    generate
        for(j=0;j<16;j=j+1)begin: channels
            localparam integer lane=(15-j)*5/16;
            wire [3:0] intensity=row[4*j+:4];
            wire [3:0] lift={1'b0,flash[lane][21:19]};
            wire [4:0] level={1'b0,intensity}+lift;
            assign lit[j]=phase[15:12]<level;
            assign ruler_lit[j]=ruler_lamps[j] && (phase[15:12] < ruler_level);
            assign burst_lit[j]=burst_lamps[j] && (phase[15:12] < burst_level);
        end
        for(j=0;j<6;j=j+1)begin: tri_colour
            assign colour[j]=phase[15:8]<{tint[4*j+:4],1'b0};
            wire [3:0] pulse=burst_rgb[4*j+:4] < burst_level ? burst_rgb[4*j+:4] : burst_level;
            assign burst_pulse[j]=phase[15:8]<{pulse,1'b0};
        end
    endgenerate
    always @(posedge clk)begin
        if(rst)begin lamps<=0;rgb<=0;end
        else if(!mode || sw[1])begin lamps<=debug_led;rgb<=0;end
        else if(sw[0] || !run || !live[4] || start)begin lamps<=0;rgb<=0;end
        else if(paused)begin lamps<=16'h0180;rgb<=0;end
        else if(burst_level != 0)begin
            lamps<=ruler_level != 0 ? ruler_lit : lit | burst_lit;
            rgb<=colour | burst_pulse;
        end
        else if(ruler_level != 0)begin lamps<=ruler_lit;rgb<=colour;end
        else begin lamps<=lit;rgb<=colour;end
    end

    // Decimal score via 20 serial shift/add-3 cycles. No large dividers.
    reg [4:0] digit_tick;
    reg [19:0] binary;
    reg [27:0] digits,decimal,adjust;
    integer i;
    always @* begin
        adjust=digits;
        for(i=0;i<7;i=i+1)
            if(digits[i*4+:4]>=5)adjust[i*4+:4]=digits[i*4+:4]+3;
    end
    always @(posedge clk)begin
        if(rst)begin digit_tick<=0;decimal<=0;end
        else if(digit_tick==0)begin binary<=score[19:0];digits<=0;digit_tick<=1;end
        else if(digit_tick==21)begin decimal<=digits;digit_tick<=0;end
        else begin
            digits<={adjust[26:0],binary[19]}; binary<=binary<<1;digit_tick<=digit_tick+1'b1;
        end
    end
    assign display=mode ? {4'h0,decimal}:score;
    assign blank=mode ? 8'h80:0;
endmodule

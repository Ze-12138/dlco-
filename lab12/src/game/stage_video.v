// Scan out one RGB444 pixel per clock. MMIO addresses are word offsets.
// The CPU owns the staging bank until COMMIT. Only VS can swap banks.
module stage_video(
    input wire clk,rst,valid,hs,vs,wr,
    input wire [9:0] x_in,
    input wire [9:0] y_in,
    input wire [15:0] bg_pixel, output wire dim,
    input wire [10:0] addr,
    input wire [31:0] data,
    output reg pending,
    output reg [31:0] frame_count,
    output wire [4:0] keys,
    output reg [11:0] rgb,
    output reg hs_out,vs_out,
    output reg commit,
    output wire [31:0] fw0,
    output wire [31:0] fw1,
    output wire [31:0] fw2,
    output wire [1:0] burst_page,
    output wire [1:0] burst_quality,
    input  wire signed [7:0] motion_x,
    input  wire signed [7:0] motion_y,
    input  wire motion_event, motion_on
);
    reg [31:0] stage[0:63], live[0:63];
    (* ram_style="block" *) reg [10:0] hud[0:2047];
    reg front,vs_d,ready;
    // Q15 reciprocal of the visible length. One shared ROM lookup at
    // MMIO write time, committed atomically with the note at VS.
    (* rom_style="distributed" *) reg [11:0] inverse_len[0:1023];
    reg [11:0] next_rate[0:23],hold_rate[0:23];
    wire [9:0] length_in=data[9:0]-data[19:10];
    integer li;
    initial for(li=0;li<1024;li=li+1)
        inverse_len[li]=li<16 ? 2048 : (32768+li/2)/li;
    integer k;
    always @(posedge clk) begin
        if (rst) begin
            vs_d<=0; pending<=0; frame_count<=0; front<=0; ready<=0; commit<=0;
        end else begin
            vs_d<=vs;
            commit<=0;
            if (wr && !pending && addr<64) begin
                stage[addr[5:0]]<=data;
                if(addr>=32 && addr<56)
                    next_rate[addr[4:0]]<=inverse_len[length_in];
                if (addr==0) pending<=1;
            end
            if (vs && !vs_d) begin
                frame_count<=frame_count+1;
                if (pending) begin
                    front<=~front;
                    ready<=1;
                    for (k=0;k<24;k=k+1) hold_rate[k]<=next_rate[k];
                    pending<=0;
                    for (k=0;k<64;k=k+1) live[k]<=stage[k];
                    commit<=1;
                end
            end
        end
    end
    always @(posedge clk)
        if (wr && !pending && addr[10]) hud[{~front,addr[9:0]}]<=data[10:0];

    assign keys={live[20][18],live[19][18],live[18][18],live[17][18],live[16][18]};
    assign fw0=live[56];
    assign fw1=live[57];
    assign fw2=live[58];
    assign burst_page=live[4][1:0];
    // Two signed normals from the chart, independent of the mirror seam.
    // A dot product avoids tangent singularities on vertical entrances.
    // Match the four input-to-x1 delays. Each axis is rendered under notes.
    wire [1:0] veil[0:1];
    genvar a;
    generate for(a=0;a<2;a=a+1) begin: chart_axis
        wire signed [9:0] nx=live[26+2*a][9:0],ny=live[26+2*a][19:10];
        wire [3:0] strength_q=live[26+2*a][23:20];
        wire signed [10:0] ax=$signed({1'b0,x_in})-11'sd400;
        wire signed [10:0] ay=$signed({1'b0,y_in})-11'sd300;
        reg signed [20:0] px,py0,bias,dist_q;
        reg [20:0] mag;
        reg [1:0] opacity;
        reg [3:0] s1,s2,s3;
        always @(posedge clk) begin
            px<=ax*nx; py0<=ay*ny; bias<=live[27+2*a][20:0];
            dist_q<=px+py0-bias;
            mag<=dist_q<0 ? -dist_q : dist_q;
            s1<=strength_q; s2<=s1; s3<=s2;
            opacity<=s3<2 ? 0 : mag<220 ? (s3>=13 ? 3 : s3>=7 ? 2 : 1) :
                mag<430 ? (s3>=11 ? 2 : s3>=5 ? 1 : 0) :
                mag<1150 && s3>=11 ? 1 : 0;
        end
        assign veil[a]=opacity;
    end endgenerate
    wire [1:0] page=live[4][1:0];
    wire [9:0] progress=live[5][9:0];
    wire [7:0] tick=live[6][7:0];
    wire [2:0] row_choice=live[63][2:0];
    wire settings=page==0 && row_choice!=0;
    wire [3:0] light_step=live[63][6:3];
    wire [1:0] quality=light_step==0 ? 2 : live[63][8:7];
    assign burst_quality=quality;
    wire [9:0] exposure=light_step==0 ? 256 : light_step*10'd51+1;
    wire [9:0] reveal=live[63][18:9];
    // Audio-clock RPE projections. Fetch a short list during vertical blank.
    // A stalled CPU keeps the previous list together with its scene.
    (* rom_style="distributed" *) reg [14:0] show_index[0:16383];
    (* rom_style="distributed" *) reg [31:0] show_lines[0:32767];
    initial begin
        $readmemh("show_index.mem",show_index);
        $readmemh("show_lines.mem",show_lines);
    end
    // Read two lists during vertical blank, using a single distributed ROM port.
    reg [4:0] fetch;
    reg [14:0] cursor;
    reg [31:0] item;
    reg [30:0] projected[0:7];
    reg [29:0] following[0:7];
    reg exhausted;
    integer q;
    always @(posedge clk) begin
        if(rst || (vs && !vs_d && pending)) begin
            fetch<=rst ? 0 : 1;
            for(q=0;q<8;q=q+1) begin projected[q]<=0; following[q]<=0; end
        end else if(fetch!=0) begin
            if(fetch==1 || fetch==11) begin
                cursor<=show_index[live[6][13:0]+(fetch==11 ? 14'd1 : 14'd0)];
                exhausted<=0;
            end else begin
                item<=show_lines[cursor];
                cursor<=cursor+1'b1;
                if(fetch!=2 && fetch!=12 && !exhausted) begin
                    if(fetch<=10) projected[fetch-3]<=item[30:0];
                    else following[fetch-13]<=item[29:0];
                    exhausted<=item[31];
                end
            end
            fetch<=fetch==20 ? 0 : fetch+1'b1;
        end
    end
    function signed [13:0] between_q4(input signed [9:0] a0,b0,input [3:0] phase);
        between_q4=($signed(a0)<<<4)+($signed(b0)-$signed(a0))*$signed({1'b0,phase});
    endfunction
    // Tick-local slot mask and sweep radius from the original chart.
    // The axis chosen for each line is its longer projected component.
    (* rom_style="distributed" *) reg [15:0] show_cues[0:16383];
    initial $readmemh("show_cues.mem",show_cues);
    reg [15:0] cue;
    reg [9:0] wave_xa,wave_ya,wave_xb,wave_yb;
    reg [1:0] wave_xc,wave_yc,wave_xd,wave_yd;
    wire [9:0] front_radius={1'b0,cue[15:8],1'b0};
    function [1:0] crest(input [9:0] d);
        crest=d<13 ? 3 : d<45 ? 2 : d<86 ? 1 : 0;
    endfunction
    always @(posedge clk) begin
        cue<=show_cues[live[6][13:0]];
        wave_xa<=x_in<400 ? 399-x_in : x_in-400;
        wave_ya<=y_in<300 ? 299-y_in : y_in-300;
        wave_xb<=wave_xa>front_radius ? wave_xa-front_radius : front_radius-wave_xa;
        wave_yb<=wave_ya>front_radius ? wave_ya-front_radius : front_radius-wave_ya;
        wave_xc<=crest(wave_xb); wave_yc<=crest(wave_yb);
        wave_xd<=wave_xc; wave_yd<=wave_yc;
    end
    wire [7:0] thin,bright,across_screen,lit_edge;

    genvar g;
    generate for(g=0;g<8;g=g+1) begin: rpe
        wire [3:0] f=projected[g][30] ? live[2][3:0] : 0;
        reg signed [11:0] nx,ny;
        reg signed [13:0] distance;
        reg [7:0] opacity;
        always @(posedge clk) begin
            nx<=between_q4($signed(projected[g][7:0]),$signed(following[g][7:0]),f);
            ny<=between_q4($signed(projected[g][15:8]),$signed(following[g][15:8]),f);
            distance<=between_q4(projected[g][25:16],following[g][25:16],f);
            opacity<=between_q4({6'b0,projected[g][29:26]},{6'b0,following[g][29:26]},f);
        end
        reg signed [22:0] px,py,bias,delta;
        reg [22:0] mag;
        reg edge_d,spine_d;
        always @(posedge clk) begin
            px<=($signed({1'b0,x_in})-11'sd400)*nx;
            py<=($signed({1'b0,y_in})-11'sd300)*ny;
            bias<=distance*8'sd127;
            delta<=px+py-bias;
            mag<=delta<0 ? -delta : delta;
            edge_d<=opacity!=0 && mag<640+opacity*20;
            spine_d<=opacity>=64 && mag<480+opacity*5;
        end
        assign across_screen[g]=nx<12'sd1440 && nx> -12'sd1440;
        assign lit_edge[g]=cue[g] && edge_d;
        assign thin[g]=edge_d;
        assign bright[g]=spine_d;
    end endgenerate
    wire [1:0] shimmer=(|bright) && quality==2 ? 2 : (|thin) && quality!=0 ? 1 : 0;
    wire [1:0] wave_stage=((|(lit_edge & across_screen)) ? wave_xd : 2'd0) |
                          ((|(lit_edge & ~across_screen)) ? wave_yd : 2'd0);
    wire intro=page==1 && live[14][0];
    wire stopped=page==1 && live[14][1];
    wire [1:0] title_opacity=live[14][3:2],rank_opacity=live[14][5:4];
    wire [1:0] medal=live[14][7:6];
    wire [9:0] span=live[15][19:10];
    assign dim=page==1;
    // One inverse transform per pixel. The moving seam lies between play
    // surfaces, so both banks share the same multipliers and note decoder.
    wire dual=live[11][31];
    wire reverse_in=dual && y_in>=live[11][9:0];
    wire [9:0] surface_y=reverse_in ? 10'd599-y_in : y_in;
    wire braid=live[7][8];
    wire counter_lane=braid && ((x_in>=160 && x_in<320) || (x_in>=480 && x_in<640));
    wire [9:0] pivot=reverse_in ? live[12][9:0] :
                     counter_lane ? live[13][9:0] : live[9][9:0];
    wire signed [7:0] slope=reverse_in ? live[11][17:10] :
                              counter_lane ? live[13][17:10] : live[7][7:0];
    reg signed [7:0] slope_a,slope_b;
    reg rev_a,rev_b,rev,rev_d;
    reg [9:0] sy_a,sy_b;
    // Three coordinate stages. Keep sync, color and text in the same pipeline.
    wire signed [10:0] cy=$signed({1'b0,surface_y})-$signed({1'b0,pivot});
    wire signed [18:0] skew=cy*slope;
    // Short notes only: opposite bends on each side. The last 32 px
    // remain straight so the head, line and key label stay aligned.
    wire signed [11:0] reach=-$signed({cy[10],cy})-12'sd32-$signed({4'b0,live[11][25:18]});
    wire [7:0] travel=!dual || reach<0 ? 0 : reach>255 ? 255 : reach[7:0];
    wire [15:0] bow=travel*travel;
    wire signed [15:0] curve=$signed({7'b0,bow[15:7]});
    // Use signed Q12.4 until both shears are complete. Floor and fraction
    // must come from the same signed word, including for negative slopes.
    reg signed [15:0] xx_q,offset_b_q,offset_q,local_y_q;
    wire signed [11:0] xx=xx_q[15:4];
    wire signed [11:0] offset=offset_q[15:4];
    wire [9:0] local_y=local_y_q[13:4];
    wire [2:0] index_a=xx<160 ? 0 : xx<320 ? 1 : xx<480 ? 2 : xx<640 ? 3 : 4;
    wire signed [11:0] center=12'sd80+$signed({1'b0,index_a})*12'sd160;
    reg [2:0] lane_b,lane;
    reg [9:0] xa,ya,xb,yb,x,y;
    // Background-only exposure pipeline. Input is the 1-cycle ROM/line
    // buffer response to (xa,ya); align its result to (x1,y1).
    (* rom_style="distributed" *) reg [6:0] noise[0:1023];
    initial $readmemh("noise.mem",noise);
    reg [6:0] threshold_bg;
    reg [11:0] bg_in;
    reg [9:0] gain;
    reg [9:0] base_r,base_g,base_b;
    reg [14:0] lum_r,lum_g,lum_b;
    reg [11:0] tint;
    wire menu=page==0 || page==3;
    wire [10:0] card_a=xa+(ya>>2);
    // Map the whole chart illustration in screen coordinates. Only the
    // aperture is slanted. Its interior is neither sheared nor stretched.
    wire [9:0] jx=x_in-10'd316, jy=y_in-10'd82;
    wire [12:0] jaddr=jy[8:2]*13'd112+jx[8:2];
    wire [63:0] photo;
    cover_rom #(.INIT_FILE("jacket.mem"),.WORDS(7840)) jacket(
        clk,(jx<448 && jy<280) ? {2'b0,jaddr} : 15'd0,jx[1:0],jy[1:0],1'b0,photo);
    wire inside_a=menu && !settings && ya>=82 && ya<362 && card_a>=407 && card_a<783;
    wire [15:0] art_pixel=inside_a ? photo[15:0] : bg_pixel;
    wire [9:0] menu_gain=inside_a ? 512 : 116;
    // A 16-pixel grid from the decoded dim bank. Horizontal and vertical
    // interpolation occupy the two existing background stages. No line RAM.
    (* rom_style="distributed" *) reg [71:0] lowpass[0:2431];
    initial $readmemh("veil.mem",lowpass);
    wire [71:0] quad=lowpass[{y_in[9:4],x_in[9:4]}];
    wire soften=page==1 && !intro;
    function [9:0] lerp16(input [5:0] a,b,input [3:0] q);
        lerp16=(16-q)*a+q*b;
    endfunction
    wire [29:0] smooth_light;
    genvar band;
    generate for(band=0;band<3;band=band+1) begin: blur
        reg [9:0] upper,lower;
        always @(posedge clk) begin
            upper<=lerp16(quad[band*6+:6],quad[18+band*6+:6],x_in[3:0]);
            lower<=lerp16(quad[36+band*6+:6],quad[54+band*6+:6],x_in[3:0]);
        end
        wire [13:0] v=(5'd16-{1'b0,ya[3:0]})*upper+ya[3:0]*lower;
        assign smooth_light[10*band+:10]=v[13:4];
    end endgenerate
    // Preserve the mean weight while halving high-frequency contrast.
    // Compress highlights before the DAC to protect white note borders.
    function [9:0] focus_light(input [9:0] sharp,softened);
        reg [11:0] total;
        begin
            total=(sharp>>1)+3*softened+2;
            focus_light=!soften ? sharp : total>=1536 ? 384+((total-1536)>>3) : total[11:2];
        end
    endfunction
    // A low-amplitude, slow sweep in the upper sky. It never changes
    // the threshold texture, foreground glyphs or note colours.
    wire [6:0] wave=tick[7] ? ~tick[6:0] : tick[6:0];
    wire [9:0] sky_distance=xa<400 ? xa : 799-xa;
    wire [10:0] radius=sky_distance+ya;
    wire [8:0] reach_light=radius<384 ? 384-radius : 0;
    wire [15:0] sky_product=reach_light*wave;
    wire [5:0] sky_gain=sky_product[15:10];
    // Song-clock light under each shell. Work in the input stage so
    // menu artwork, notes and foreground text retain their colours.
    wire [31:0] shell=x_in<264 ? live[56] : x_in<536 ? live[57] : live[58];
    wire [9:0] sx0=x_in<264 ? 128 : x_in<536 ? 400 : 672;
    wire [9:0] sy0={3'b0,shell[14:8]}+(shell[18] ? 212 : 106);
    wire [9:0] sx_dist=x_in>sx0 ? x_in-sx0 : sx0-x_in;
    wire [9:0] sy_dist=y_in>sy0 ? y_in-sy0 : sy0-y_in;
    wire [11:0] glow_dist=2*sx_dist+sy_dist+shell[6:0]*9;
    wire [7:0] vignette=y_in<160 ? 160-y_in : y_in>=536 ? y_in-536 : 0;
    wire [17:0] occlusion=exposure*vignette;
    reg [8:0] shade_a;
    reg [5:0] reflection_a;
    reg backlit;
    always @(posedge clk) begin
        shade_a<=occlusion[16:8];
        reflection_a<=quality==2 && shell[31] && glow_dist<224 ?
                      (224-glow_dist)>>2 : 0;
        backlit<=lum_g>=12288 || lum_r>=16384;
    end
    // Soft coloured light in the existing pre-DAC precision. The gradient
    // falls to zero before a shell crosses into its neighbour's window.
    reg [10:0] haze_a;
    reg [1:0] hue_a,hue_b;
    reg [7:0] haze_b;
    reg [11:0] haze_r,haze_g,haze_u;
    wire [10:0] radial=sx_dist>sy_dist ? sx_dist+(sy_dist>>1) : sy_dist+(sx_dist>>1);
    always @(posedge clk) begin
        haze_a<=page==1 && !intro && quality==2 && shell[31] ?
                radial+shell[6:0]*3 : 11'd255;
        hue_a<=shell[17:16]; hue_b<=hue_a;
        haze_b<=haze_a<124 ? 124-haze_a : 0;
        haze_r<=hue_b==1 ? haze_b*6 : haze_b*32;
        haze_g<=hue_b==2 ? haze_b*8 : haze_b*21;
        haze_u<=hue_b==0 ? haze_b*5 : haze_b*28;
    end
    function [9:0] level(input [5:0] v);
        level=15*v+(v>>2); // 0..960 in units of 1/64 DAC step
    endfunction
    function [3:0] dac(input [14:0] light,input [6:0] rank,input [11:0] lift);
        reg [15:0] sum;
        begin
            sum=light+{rank,4'b1000}+lift;
            dac=sum[15] ? 4'hf : sum[14:11];
        end
    endfunction
    always @(posedge clk) begin
        base_r<=focus_light(level({art_pixel[15:11],art_pixel[15]}),smooth_light[29:20]);
        base_g<=focus_light(level(art_pixel[10:5]),smooth_light[19:10]);
        base_b<=focus_light(level({art_pixel[4:0],art_pixel[4]}),smooth_light[9:0]);
        gain<=settings ? exposure : menu ? menu_gain : intro ? live[15][9:0] :
              page==1 ? exposure-shade_a+sky_gain+reflection_a+
                       (quality==0 ? 0 : live[30][5:0]) : 512;
        lum_r<=({9'b0,base_r}*gain)>>4;
        lum_g<=({9'b0,base_g}*gain)>>4;
        lum_b<=({9'b0,base_b}*gain)>>4;
        tint<=menu && !settings ? (512-gain)*6 : 0;
        threshold_bg<=noise[{yb[4:0],xb[4:0]}];
        bg_in<={dac(lum_r,threshold_bg,haze_r),dac(lum_g,threshold_bg,(tint>>1)|haze_g),
                dac(lum_b,threshold_bg,tint|haze_u)};
    end
    reg [2:0] sync_a,sync_b,sync_c;
    // Holds use one affine basis across the entire rectangle, including
    // its head and end cap. With m = slope/128 the two gradients are
    // (1,m) and (-m,1). The second projection must use the original X.
    // Neither the curved approach nor the first shear feeds this path.
    reg signed [15:0] hold_x_a,hold_u_b,hold_u,hold_v;
    reg signed [11:0] hold_x_b;
    wire signed [11:0] straight_x=hold_x_a[15:4];
    wire [2:0] hold_index=straight_x<160 ? 0 : straight_x<320 ? 1 :
                          straight_x<480 ? 2 : straight_x<640 ? 3 : 4;
    wire signed [11:0] hold_center=12'sd80+$signed({1'b0,hold_index})*12'sd160;
    reg [2:0] hold_lane_b,hold_lane;
    wire signed [19:0] hold_tilt=hold_x_b*slope_b;
    wire signed [23:0] tilt=offset_b_q*slope_b;
    always @(posedge clk) begin
        xx_q<=$signed({2'b0,x_in,4'b0})+(skew>>>3)+(reverse_in ? -curve : curve);
        hold_x_a<=$signed({2'b0,x_in,4'b0})+((skew+19'sd4)>>>3);
        hold_x_b<=$signed({2'b0,xa})-hold_center;
        hold_u_b<=hold_x_a-$signed({hold_center,4'b0});
        hold_lane_b<=hold_index; hold_lane<=hold_lane_b;
        hold_u<=hold_u_b;
        hold_v<=$signed({2'b0,sy_b,4'b0})-((hold_tilt+20'sd4)>>>3);
        slope_a<=slope; slope_b<=slope_a;
        sy_a<=surface_y; sy_b<=sy_a;
        rev_a<=reverse_in; rev_b<=rev_a; rev<=rev_b; rev_d<=rev;
        lane_b<=index_a;
        offset_b_q<=xx_q-$signed({center,4'b0});
        lane<=lane_b;
        offset_q<=offset_b_q;
        local_y_q<=$signed({2'b0,sy_b,4'b0})-(tilt>>>7);
        xa<=x_in; xb<=xa; x<=xb;
        ya<=y_in; yb<=ya; y<=yb;
        sync_a<={valid,hs,vs}; sync_b<=sync_a; sync_c<=sync_b;

    end
    wire [31:0] pad=rev ? live[21+lane] : live[16+lane];
    wire [9:0] extent=rev ? live[12][19:10] : live[10][9:0];
    wire [9:0] py=10'd256+local_y;
    // Independent column gates avoid a neighbouring curved key reusing
    // a straight stem descriptor. Include both horizontal AA taps.
    wire in_hold_column=hold_u>=-16'sd800 && hold_u<16'sd800;
    wire in_short_column=offset_q>=-16'sd800 && offset_q<16'sd800;
    wire [9:0] hold_py=10'd256+hold_v[13:4];
    wire [4:0] age=pad[23:19];
    wire [9:0] from_center=x<400 ? 399-x : x-400;
    // Evaluate two local rows. The two columns share the same row descriptor.
    // In particular, the row just above a long note must see its top cap
    // in the next sample, even when there is no head at this pixel.
    // [11] simultaneous keys, [10] valid, [9:8] direction, [7:5] kind.
    reg [11:0] note[0:1];
    reg [1:0] stem,cap,line_hit;
    reg [9:0] z;
    reg [11:0] rate;
    reg [3:0] row_shift[0:1];
    genvar r;
    generate for(r=0;r<2;r=r+1) begin: sample_row
        wire [9:0] sample_y=py+r;
        wire [9:0] hold_y=hold_py+r;
        wire [9:0] line_delta=local_y+r-pad[9:0];
        reg [11:0] head;
        reg [9:0] depth;
        reg [11:0] scale;
        reg stem0,cap0;
        reg [3:0] shift,sub;
        reg [9:0] hy,sy;
        integer i;
        reg [31:0] obj;
        always @* begin
            shift=0; head=0; stem0=0; cap0=0; depth=0; scale=0;
            for(i=32;i<56;i=i+1) begin
                obj=live[i];
                sub=obj[25:23]==1 ? {obj[30],obj[27:26],1'b0} : {obj[19:17],1'b0};
                hy=hold_y-(hold_v[3:0]<sub);
                sy=sample_y-(local_y_q[3:0]<sub);
                if(obj[31] && obj[28]==rev) begin
                    if(obj[25:23]==1 && obj[22:20]==hold_lane && in_hold_column) begin
                        if(hy+12>=obj[9:0] && hy<=obj[9:0]+12) begin
                            head=head | {obj[29],1'b1,2'b0,obj[25:23],(hy[4:0]-obj[4:0]+5'd12)};
                            shift=shift | sub;
                        end
                        if(hy<=obj[9:0] && hy>=obj[19:10]) begin
                            stem0=1;
                            shift=shift | sub;
                            depth=depth | (obj[9:0]-hy);
                            scale=scale | hold_rate[i-32];
                            if(hy<=obj[19:10]+1) cap0=1;
                        end
                    end else if(obj[25:23]!=1 && obj[22:20]==lane && in_short_column &&
                                sy+12>=obj[9:0] && sy<=obj[9:0]+12) begin
                        head=head | {obj[29],1'b1,obj[27:23],(sy[4:0]-obj[4:0]+5'd12)};
                        shift=shift | sub;
                    end
                end
            end
        end
        always @(posedge clk) begin
            row_shift[r]<=shift;
            note[r]<=head; stem[r]<=stem0; cap[r]<=cap0;
            line_hit[r]<=(line_delta<=1 || line_delta==1023) && from_center<extent &&
                (!braid || (offset>=-54 && offset<54));
        end
        if(r==0) always @(posedge clk) begin z<=depth; rate<=scale; end
    end endgenerate
    (* rom_style="block" *) reg [31:0] font[0:4095];
    (* rom_style="distributed" *) reg [8:0] logo_codes[0:4095];
    (* rom_style="distributed" *) reg [31:0] logo_dict[0:511];
    (* rom_style="distributed" *) reg [19:0] tiny[0:2047];
    (* rom_style="distributed" *) reg [7:0] sparks[0:16383];
    // Repeated 4x4 alpha patterns live in LUT ROM to free 16 RAMB36s.
    (* rom_style="distributed" *) reg [10:0] tiles[0:16383];
    (* rom_style="distributed" *) reg [31:0] patterns[0:2047];

    initial begin
        $readmemh("type.mem",font);
        $readmemh("small.mem",tiny);
        $readmemh("logo_codes.mem",logo_codes);
        $readmemh("logo_dict.mem",logo_dict);
        $readmemh("sparks.mem",sparks);
        $readmemh("pulse_index.mem",tiles);
        $readmemh("pulse_tiles.mem",patterns);

    end
    wire [9:0] tx=(x>=80 && x<720) ? x-80 : 0;
    wire [9:0] ty=(y>=60 && y<540) ? y-60 : 0;
    wire [9:0] lx=x-(intro ? 144:4);
    wire [9:0] ly=y-(intro ? 148:68);
    // Capture device state only in vertical blank. The effect never modifies
    // the geometry, HUD, playfield or the regular result fireworks.
    reg stars_on, event_d;
    reg signed [7:0] drift_x,drift_y;
    reg [5:0] sky_age;
    reg [1:0] sky_page;
    always @(posedge clk) begin
        if (rst) begin
            stars_on<=0; event_d<=0; drift_x<=0; drift_y<=0; sky_age<=48; sky_page<=0;
        end else if (vs && !vs_d) begin
            stars_on<=motion_on;
            drift_x<=motion_x; drift_y<=motion_y;
            event_d<=motion_event;
            sky_page<=pending ? stage[4][1:0] : page;
            if (!motion_on || !menu || settings) sky_age<=48;
            else if (motion_event && !event_d) sky_age<=0;
            else if (sky_age<48) sky_age<=sky_age+1'b1;
        end
    end
    // Sample the existing 128x128 spark trajectory at native scale.
    wire [9:0] fx=x+112;
    wire [9:0] fy=y+36;
    wire [9:0] hit_y=local_y-pad[9:0]+64;
    wire [9:0] hit_x=offset+64;
    wire [10:0] up=486-y;
    function [2:0] beam_edge(input [13:0] p,q,input [4:0] width);
        reg [13:0] d;
        begin
            d=p>q ? p-q : q-p;
            beam_edge=d<=width/2 ? 7 : d<=width ? 4 : d<width*2 ? 1 : 0;
        end
    endfunction
    wire [2:0] ray=beam_edge(from_center*8,up,8) | beam_edge(from_center*8,up*4,8)
               | beam_edge(from_center*6,up*7,8) | beam_edge(from_center*3,up*8,8);
    // Compact headers and footer. The middle region uses the larger font.
    wire banner=page==1 && (y<96 || y>=560);
    wire mini=banner && (y>=32 || x<170);
    wire combo_area=banner && x>=290 && x<510 && y<48;
    wire grade_area=banner && y>=64 && y<96;
    wire [1:0] pop=combo_area && y<32 ? live[3][1:0] : 0;
    wire signed [13:0] pop_x=(14'sd400-$signed({1'b0,x}))*$signed({1'b0,pop});
    wire signed [11:0] pop_y=(12'sd16-$signed({1'b0,y}))*$signed({1'b0,pop});
    wire [9:0] hud_x=x+(pop_x>>>4);
    wire [4:0] hud_y=grade_area ? y-live[3][8:6] : y+(pop_y>>>4);
    wire [9:0] hx=mini ? (y>=560 ? (x<400 ? x : x-400) : y<32 ? x : x-200) :
                 banner ? (x<600 ? hud_x-80 : x-144) : tx;
    // BEGIN generated panel map
    reg [28:0] ui_b;
    always @(posedge clk) begin
        ui_b<=0;
        if(page==0 && !settings) begin
            if(xa>=48 && xa<192 && ya>=23 && ya<55) ui_b<={1'b1,2'd0,10'd0,10'd48,6'd23};
            if(xa>=228 && xa<318 && ya>=32 && ya<48) ui_b<={1'b1,2'd1,10'd20,10'd228,6'd32};
            if(xa>=51 && xa<121 && ya>=135 && ya<151) ui_b<={1'b1,2'd1,10'd90,10'd51,6'd7};
            if(xa>=186 && xa<286 && ya>=135 && ya<151) ui_b<={1'b1,2'd1,10'd100,10'd186,6'd7};
            if(xa>=55 && xa<183 && ya>=193 && ya<225) ui_b<={1'b1,2'd3,10'd40,10'd55,6'd1};
            if(xa>=40 && xa<210 && ya>=242 && ya<258) ui_b<={1'b1,2'd1,10'd52,10'd40,6'd50};
            if(xa>=245 && xa<293 && ya>=180 && ya<244) ui_b<={1'b1,2'd2,10'd80,10'd245,6'd52};
            if(xa>=249 && xa<269 && ya>=245 && ya<261) ui_b<={1'b1,2'd1,10'd85,10'd249,6'd53};
            if(xa>=42 && xa<234 && ya>=305 && ya<337) ui_b<={1'b1,2'd0,10'd120,10'd42,6'd49};
            if(xa>=42 && xa<242 && ya>=344 && ya<360) ui_b<={1'b1,2'd1,10'd140,10'd42,6'd24};
            if(xa>=42 && xa<252 && ya>=412 && ya<428) ui_b<={1'b1,2'd1,10'd400,10'd42,6'd28};
            if(xa>=399 && xa<539 && ya>=32 && ya<48) ui_b<={1'b1,2'd1,10'd180,10'd399,6'd32};
            if(xa>=466 && xa<596 && ya>=383 && ya<399) ui_b<={1'b1,2'd1,10'd200,10'd466,6'd63};
            if(xa>=461 && xa<545 && ya>=406 && ya<438) ui_b<={1'b1,2'd0,10'd216,10'd461,6'd22};
            if(xa>=559 && xa<629 && ya>=414 && ya<430) ui_b<={1'b1,2'd1,10'd225,10'd559,6'd30};
            if(xa>=645 && xa<669 && ya>=379 && ya<443) ui_b<={1'b1,2'd2,10'd235,10'd645,6'd59};
            if(xa>=43 && xa<415 && ya>=478 && ya<510) ui_b<={1'b1,2'd0,10'd240,10'd43,6'd30};
            if(xa>=43 && xa<443 && ya>=522 && ya<538) ui_b<={1'b1,2'd1,10'd280,10'd43,6'd10};
            if(xa>=43 && xa<353 && ya>=557 && ya<573) ui_b<={1'b1,2'd1,10'd320,10'd43,6'd45};
            if(xa>=633 && xa<729 && ya>=490 && ya<554) ui_b<={1'b1,2'd2,10'd360,10'd633,6'd42};
            if(xa>=647 && xa<697 && ya>=550 && ya<566) ui_b<={1'b1,2'd1,10'd370,10'd647,6'd38};
            if(xa>=304 && xa<316 && ya>=385 && ya<417) ui_b<={1'b1,2'd0,10'd160,10'd304,6'd1};
            if(xa>=296 && xa<316 && ya>=419 && ya<435) ui_b<={1'b1,2'd1,10'd163,10'd296,6'd35};
            if(xa>=358 && xa<370 && ya>=385 && ya<417) ui_b<={1'b1,2'd0,10'd166,10'd358,6'd1};
            if(xa>=350 && xa<370 && ya>=419 && ya<435) ui_b<={1'b1,2'd1,10'd169,10'd350,6'd35};
            if(xa>=406 && xa<430 && ya>=385 && ya<417) ui_b<={1'b1,2'd0,10'd172,10'd406,6'd1};
            if(xa>=404 && xa<424 && ya>=419 && ya<435) ui_b<={1'b1,2'd1,10'd175,10'd404,6'd35};
            if(xa>=632 && xa<742 && ya>=32 && ya<48) ui_b<={1'b1,2'd1,10'd29,10'd632,6'd32};
        end
        if(page==3) begin
            if(xa>=48 && xa<168 && ya>=23 && ya<55) ui_b<={1'b1,2'd0,10'd0,10'd48,6'd23};
            if(xa>=217 && xa<497 && ya>=32 && ya<48) ui_b<={1'b1,2'd1,10'd40,10'd217,6'd32};
            if(xa>=44 && xa<134 && ya>=100 && ya<116) ui_b<={1'b1,2'd1,10'd120,10'd44,6'd36};
            if(xa>=39 && xa<207 && ya>=121 && ya<185) ui_b<={1'b1,2'd2,10'd139,10'd39,6'd57};
            if(xa>=254 && xa<278 && ya>=120 && ya<184) ui_b<={1'b1,2'd2,10'd148,10'd254,6'd56};
            if(xa>=45 && xa<237 && ya>=195 && ya<227) ui_b<={1'b1,2'd0,10'd160,10'd45,6'd3};
            if(xa>=45 && xa<237 && ya>=232 && ya<264) ui_b<={1'b1,2'd0,10'd180,10'd45,6'd40};
            if(xa>=317 && xa<445 && ya>=393 && ya<425) ui_b<={1'b1,2'd3,10'd80,10'd317,6'd9};
            if(xa>=498 && xa<642 && ya>=394 && ya<426) ui_b<={1'b1,2'd0,10'd90,10'd498,6'd10};
            if(xa>=42 && xa<412 && ya>=464 && ya<480) ui_b<={1'b1,2'd1,10'd360,10'd42,6'd16};
            if(xa>=428 && xa<768 && ya>=464 && ya<480) ui_b<={1'b1,2'd1,10'd400,10'd428,6'd16};
            if(xa>=18 && xa<498 && ya>=490 && ya<522) ui_b<={1'b1,2'd0,10'd440,10'd18,6'd42};
            if(xa>=18 && xa<498 && ya>=524 && ya<556) ui_b<={1'b1,2'd0,10'd480,10'd18,6'd12};
            if(xa>=43 && xa<433 && ya>=572 && ya<588) ui_b<={1'b1,2'd1,10'd520,10'd43,6'd60};
            if(xa>=640 && xa<700 && ya>=495 && ya<527) ui_b<={1'b1,2'd0,10'd560,10'd640,6'd47};
            if(xa>=650 && xa<680 && ya>=537 && ya<553) ui_b<={1'b1,2'd1,10'd570,10'd650,6'd25};
            if(xa>=46 && xa<130 && ya>=292 && ya<324) ui_b<={1'b1,2'd0,10'd200,10'd46,6'd36};
            if(xa>=188 && xa<224 && ya>=292 && ya<324) ui_b<={1'b1,2'd0,10'd212,10'd188,6'd36};
            if(xa>=46 && xa<130 && ya>=324 && ya<356) ui_b<={1'b1,2'd0,10'd240,10'd46,6'd4};
            if(xa>=188 && xa<224 && ya>=324 && ya<356) ui_b<={1'b1,2'd0,10'd252,10'd188,6'd4};
            if(xa>=46 && xa<130 && ya>=356 && ya<388) ui_b<={1'b1,2'd0,10'd280,10'd46,6'd36};
            if(xa>=188 && xa<224 && ya>=356 && ya<388) ui_b<={1'b1,2'd0,10'd292,10'd188,6'd36};
            if(xa>=46 && xa<130 && ya>=388 && ya<420) ui_b<={1'b1,2'd0,10'd320,10'd46,6'd4};
            if(xa>=188 && xa<224 && ya>=388 && ya<420) ui_b<={1'b1,2'd0,10'd332,10'd188,6'd4};
        end
        if(settings) begin
            if(xa>=54 && xa<174 && ya>=24 && ya<56) ui_b<={1'b1,2'd0,10'd0,10'd54,6'd24};
            if(xa>=503 && xa<743 && ya>=32 && ya<48) ui_b<={1'b1,2'd1,10'd40,10'd503,6'd32};
            if(xa>=179 && xa<579 && ya>=528 && ya<544) ui_b<={1'b1,2'd1,10'd80,10'd179,6'd16};
            if(xa>=124 && xa<280 && ya>=108 && ya<140) ui_b<={1'b1,2'd0,10'd120,10'd124,6'd44};
            if(xa>=587 && xa<683 && ya>=108 && ya<140) ui_b<={1'b1,2'd0,10'd140,10'd587,6'd44};
            if(xa>=124 && xa<280 && ya>=172 && ya<204) ui_b<={1'b1,2'd0,10'd160,10'd124,6'd44};
            if(xa>=587 && xa<683 && ya>=172 && ya<204) ui_b<={1'b1,2'd0,10'd180,10'd587,6'd44};
            if(xa>=124 && xa<280 && ya>=236 && ya<268) ui_b<={1'b1,2'd0,10'd200,10'd124,6'd44};
            if(xa>=587 && xa<683 && ya>=236 && ya<268) ui_b<={1'b1,2'd0,10'd220,10'd587,6'd44};
            if(xa>=124 && xa<280 && ya>=300 && ya<332) ui_b<={1'b1,2'd0,10'd240,10'd124,6'd44};
            if(xa>=587 && xa<683 && ya>=300 && ya<332) ui_b<={1'b1,2'd0,10'd260,10'd587,6'd44};
            if(xa>=124 && xa<280 && ya>=364 && ya<396) ui_b<={1'b1,2'd0,10'd280,10'd124,6'd44};
            if(xa>=587 && xa<683 && ya>=364 && ya<396) ui_b<={1'b1,2'd0,10'd300,10'd587,6'd44};
            if(xa>=124 && xa<280 && ya>=428 && ya<460) ui_b<={1'b1,2'd0,10'd320,10'd124,6'd44};
            if(xa>=587 && xa<683 && ya>=428 && ya<460) ui_b<={1'b1,2'd0,10'd340,10'd587,6'd44};
        end
    end
    // END generated panel map
    wire [1:0] style_b=ui_b[27:26];
    wire [9:0] ux=xb-ui_b[15:6]-((ui_b[25:16]==80 && live[59][1:0]!=0)?12:0);
    wire [5:0] uy=yb[5:0]-ui_b[5:0];
    wire [8:0] glyph_x=style_b==2 ? ux[9:1] : ux[8:0];
    reg [8:0] ux_c;
    reg [5:0] ui_col;
    reg [9:0] ui_base;
    reg [4:0] ui_row;
    reg [1:0] ui_style;
    reg ui_show;
    always @(posedge clk) begin
        ux_c<=glyph_x;
        ui_col<=style_b==1 ? glyph_x/10 : style_b==3 ? glyph_x>>4 : glyph_x/12;
        ui_base<=ui_b[25:16];
        ui_show<=ui_b[28] && !ux[9];
        ui_row<=style_b==2 ? uy[5:1] : uy[4:0];
        ui_style<=style_b;
    end
    wire [3:0] ui_bit=ui_style==3 ? ux_c[3:0] :
                         ui_style==1 ? ux_c-ui_col*10 : ux_c-ui_col*12+2;
    wire [5:0] hc=mini ? hx/10 : hx[9:4];
    wire [3:0] hr=banner ? (y>=560 ? 14 : y[6:5]) : ty[8:5];
    wire [9:0] cellno=menu ? ui_base+ui_col : hr*40+hc;
    wire show=stopped || intro ? (x>=80 && x<720 && y>=220 && y<380) :
        menu ? ui_show : banner ? (y>=560 ? (y>=568 && y<584 && (x<240 || x>=640)) :
                       y>=32 ? (x>=200 && x<600) :
                       (x<100 || (x>=290 && x<510) || x>=640 && x<784)) :
                       (x>=80 && x<720 && y>=60 && y<540 && (page!=1 || (y>=200 && y<330)));
    reg [10:0] glyph;
    reg [31:0] glyph_row;
    reg [8:0] logo_code;
    wire [31:0] logo_row=logo_dict[logo_code];
    reg [19:0] mini_row;
    reg [10:0] tile;
    reg [3:0] subpixel;
    wire [31:0] pattern_word=patterns[tile];
    wire [1:0] flash=pattern_word[{subpixel,1'b0}+:2];
    reg [2:0] fan;
    reg [7:0] spark;
    wire scenic=stars_on && menu && !settings && sky_page==page;
    wire [9:0] dust_x=x-{{2{drift_x[7]}},drift_x};
    wire [9:0] dust_y=y-{{2{drift_y[7]}},drift_y};
    wire [6:0] comet_x=dust_x[6:0]-7'd36; // centre (228,118)
    wire [6:0] comet_y=dust_y[6:0]-7'd54;
    wire sky_window=scenic && sky_age<48 && x>=151 && x<305 && y>65 && y<170 &&
                    dust_x>=164 && dust_x<292 && dust_y>=54 && dust_y<182;
    wire [6:0] shell_phase={sky_age,1'b0};
    wire [6:0] shell_tail=shell_phase-spark[6:0];
    reg window_d,dust_d,twinkle_d;
    wire [6:0] sx=dust_x[6:0]^{dust_y[8:6],4'b0};
    wire [5:0] sy=dust_y[5:0]^{dust_x[9:7],3'b0};
    wire sparkle=(sx==20 && sy>=28 && sy<=32) || (sy==30 && sx>=18 && sx<=22);
    always @(posedge clk) begin
        window_d<=sky_window;
        twinkle_d<=sparkle && (frame_count[5]^dust_x[7]);
        dust_d<=scenic && ((y>67 && y<170 && x<350) || (y>459 && x<550)) &&
                (sparkle || (sx==84 && sy==12) || (sx==52 && sy==52) || (sx==104 && sy==24));
    end
    reg [6:0] phase1;
    // Reuse the trajectory texture. Each 256 px sky window has its own
    // song-clock phase, vertical origin and colour, latched at VS.
    wire [31:0] bloom=x<264 ? live[56] : x<536 ? live[57] : live[58];
    wire [9:0] bx=x-(x<264 ? 0 : x<536 ? 272 : 544);
    wire [9:0] by=y-bloom[14:8];
    wire [8:0] adx=bx<128 ? 127-bx : bx-128;
    wire [8:0] ady=by<106 ? 105-by : by-106;
    // Large three-ring firework, indexed by the audio clock, not frame count.
    // Use the spare LUT capacity to leave the block RAM budget unchanged.
    (* rom_style="distributed" *) reg [11:0] petals[0:16383];
    initial $readmemh("festival.mem",petals);
    wire [6:0] grand_age=live[57][6:0];
    wire grand=live[57][31] && live[57][18];
    // Two brief, opposite displacements affect the distant sky alone.
    wire [9:0] sky_dx=grand_age<2 ? 2 : grand_age<4 ? 10'd1023 : 0;
    wire [9:0] gx=xa-144+sky_dx, gy=ya-live[57][14:8];
    reg [11:0] point_b;
    reg [1:0] gx_b,gy_b;
    reg range_b,core_b,core_c,core_d;
    reg [6:0] delta_c;
    reg [2:0] radius_c;
    reg available_c,pink_c,pink_d;
    reg [1:0] petal_alpha;
    reg white_d;
    function [1:0] dist2(input [1:0] p,q);
        dist2=p>q ? p-q : q-p;
    endfunction
    wire [9:0] shell_x=gx>=256 ? gx-256 : 255-gx;
    wire [9:0] shell_y=gy>=212 ? gy-212 : 211-gy;
    wire [9:0] rocket=x<264 ? live[60][9:0] : x<536 ? live[61][9:0] : live[62][9:0];
    wire [9:0] plume=y-rocket;
    reg [1:0] lift_alpha;
    always @(posedge clk) begin
        point_b<=petals[{gy[8:2],gx[8:2]}];
        gx_b<=gx[1:0]; gy_b<=gy[1:0];
        range_b<=grand && gx<512 && gy<512;
        core_b<=grand && grand_age<7 && shell_x<46 && shell_y<46 &&
                 (shell_x<2 || shell_y<2 || shell_x+shell_y<13);
        core_c<=core_b; core_d<=core_c;
        delta_c<=grand_age-point_b[6:0];
        available_c<=range_b && point_b[6:0]!=0 && grand_age>=point_b[6:0];
        pink_c<=point_b[11]; pink_d<=pink_c;
        radius_c<={1'b0,dist2(gx_b,point_b[8:7])}+dist2(gy_b,point_b[10:9]);
        white_d<=delta_c<3;
        petal_alpha<=!available_c ? 0 : delta_c<5 && radius_c<=1 ? 3 :
                     delta_c<11 && radius_c<=1 ? 2 :
                     delta_c<25 && radius_c==0 ? 1 : 0;
        lift_alpha<=rocket==0 || plume>=43 ? 0 :
                    (plume<6 && adx<2) ? 3 : adx==0 ? (plume<20 ? 2 : 1) : 0;
    end
    // A second, smaller shell behind the near burst. Stagger launches
    // in song time. Mirroring changes its side without moving the origin.
    (* rom_style="block" *) reg [7:0] far_map[0:4095];
    initial $readmemh("distant.mem",far_map);
    wire [9:0] far_x=x_in-sx0+(shell[16] ? 10'd122 : 10'd6);
    wire [9:0] far_y=y_in-{3'b0,shell[14:8]}-10'd9;
    reg [7:0] far_tex;
    reg far_valid_a,far_valid_b,far_tip_b;
    reg [6:0] far_age_a,far_dt_b;
    reg [1:0] far_pos_a,far_alpha_c,far_alpha_d;
    reg [1:0] far_hue_a,far_hue_b,far_hue_c,far_hue_d;
    wire [6:0] far_delay=shell[18] ? 12 : shell[17] ? 25 : 19;
    always @(posedge clk) begin
        far_tex<=far_map[{far_y[6:1],far_x[6:1]}];
        far_pos_a<={far_y[0],far_x[0]};
        far_hue_a<=shell[17:16]; far_hue_b<=far_hue_a;
        far_hue_c<=far_hue_b; far_hue_d<=far_hue_c;
        far_valid_a<=shell[31] && far_x<128 && far_y<128 && shell[6:0]>=far_delay;
        far_age_a<=shell[6:0]-far_delay;
        far_dt_b<=far_age_a-far_tex[5:0];
        far_tip_b<=far_tex[7:6]==far_pos_a;
        far_valid_b<=far_valid_a && far_tex[5:0]!=0 && far_age_a>=far_tex[5:0];
        far_alpha_c<=!far_valid_b ? 0 : far_dt_b<3 ? (far_tip_b ? 2 : 1) :
                     (far_dt_b<14 && far_tip_b) ? 1 : 0;
        far_alpha_d<=far_alpha_c;
    end
    wire [11:0] far_ink=far_hue_d==0 ? 12'h8df : far_hue_d==1 ? 12'hfb9 : 12'habe;
    reg sky_active,ignition;
    reg [1:0] hue;
    reg [9:0] x1,y1;
    // Either bilinear row can be the first visible row of a hold.
    // Route its complete Q4 coordinate, not just the integer column.
    reg signed [15:0] short_u1,long_u1;
    reg [3:0] short_fy1,long_fy1;
    wire long_sample=(|stem) || (note[0][10] && note[0][7:5]==1) ||
                                  (note[1][10] && note[1][7:5]==1);
    wire signed [15:0] sample_u=long_sample ? long_u1 : short_u1;
    wire signed [11:0] dx=sample_u[15:4];
    wire [3:0] fx1=sample_u[3:0];
    wire [3:0] fy1=(long_sample ? long_fy1 : short_fy1)-(row_shift[0]|row_shift[1]);
    reg lit;
    reg [4:0] scan;
    reg [3:0] bitno;
    reg enabled,small_text,prompt;
    reg [1:0] limit0,limit1;
    reg [6:0] key_id;
    reg [3:0] key_y,key_x;
    reg [2:0] sync_d,sync_e,sync_f,sync_g;
    // Four staggered sparks rise along the sides of a held note. The head
    // burst uses the existing alpha ROM and runs just once, independently.
    function shard(input [9:0] px,py, input [7:0] cx,cy0,input [2:0] size);
        reg [9:0] ax,ay;
        begin
            ax=px>cx ? px-cx : cx-px;
            ay=py>cy0 ? py-cy0 : cy0-py;
            shard=(ax<=size && ay<=size);
        end
    endfunction
    wire [7:0] life={4'd0,age[3:0]};
    wire [7:0] fall=(life*life)>>3;
    wire [4:0] rise0=tick[4:0]+{lane,2'b00};
    wire [4:0] rise1=rise0+5'd8, rise2=rise0+5'd16, rise3=rise0+5'd24;
    function ember(input [9:0] px,py,input [4:0] step,input right);
        reg [7:0] drift;
        begin
            drift=8'd40+(step>>1);
            ember=step>0 && step<31 &&
                shard(px,py,right ? 8'd64+drift : 8'd64-drift,
                      8'd66-2*step,step<4 || step>=26 ? 1 : step<18 ? 3 : 2);
        end
    endfunction
    wire fleck=ember(hit_x,hit_y,rise0,0) || ember(hit_x,hit_y,rise1,1) ||
               ember(hit_x,hit_y,rise2,0) || ember(hit_x,hit_y,rise3,1);
    reg speck;
    // Per-key grade and sustain arrive atomically with the landing coordinates.
    // Good is blue. Bad fractures, while Miss fades in one piece.
    wire [1:0] grade=pad[12:11];
    wire sustain=pad[13];
    wire release_fx=pad[14];
    wire [2:0] breathe=tick[3] ? ~tick[2:0] : tick[2:0];
    // A released hold continues the expansion without retriggering the
    // centre. Different lanes mirror the same 16-frame particle field.
    wire [3:0] frame_fx=release_fx && age<12 ? age[3:0]+4'd4 : age[3:0];
    wire [6:0] burst_x=hit_x[6:0]^{7{lane[0]^rev}};
    wire [6:0] burst_y=hit_y[6:0]^{7{lane[1]}};
    wire [9:0] side_x=offset<0 ? -offset : offset;
    wire [9:0] drop=hit_y-10'd68-({6'b0,age[3:0]}<<1)-fall-
                     (side_x>>3)-(offset<0 ? 3 : 0);

    // Direction in local note coordinates. Rotate the paired chevrons
    // with the judgement line without changing the note transform.
    wire [2:0] gesture=pad[17:15];
    wire [9:0] along=gesture==1 ? 64-hit_x : gesture==2 ? hit_x-64 :
                      gesture==3 ? 64-hit_y : hit_y-64;
    wire [9:0] across=gesture<3 ? (hit_y>=64 ? hit_y-64 : 64-hit_y) : side_x;
    wire [9:0] tip=along+(across>>1)-(age<<2);
    wire ribbon=quality==2 && gesture!=0 && age<12 && along<60 &&
                along<22+(age<<2) && along>=(age<<1) &&
                (across<=1 || (across>=5 && across<7 && along>12));
    wire sweep_fx=gesture!=0 && age<12 && along<64 && across<19 &&
                    ((tip>=11 && tip<15) || (tip>=22 && tip<25));
    // Split each bad strike into three pieces per side, separating as they fall.
    wire [9:0] fragment_x=side_x-life;
    wire [9:0] fragment_y=drop-((fragment_x>=17 && fragment_x<29) ? life : 0);
    wire pieces=age<14 && fragment_y<5 &&
                 ((fragment_x>=3 && fragment_x<15) || (fragment_x>=17 && fragment_x<29) ||
                  (fragment_x>=31 && fragment_x<42));
    wire [9:0] slip=hit_y-10'd64-({6'd0,age[3:0]}<<1);
    wire miss_mark=age<12 && side_x<42 && (slip<=2 || slip>=1022);
    reg sweep_d,ribbon_d,distant_d;
    reg [1:0] ghost_d,grade_d,aura;
    reg sustain_d,release_d;
    reg [3:0] age_d;
    wire [9:0] gap=local_y>pad[9:0] ? local_y-pad[9:0] : pad[9:0]-local_y;

    // A one-texel centre with low coverage on both sides. The alpha
    // travels with each local row, including the bottom AA sample.
    reg [1:0] line_middle;
    reg [1:0] line_gain;
    wire [9:0] remaining=extent-from_center;
    always @(posedge clk) begin
        line_middle[0]<=local_y==pad[9:0];
        line_middle[1]<=local_y+10'd1==pad[9:0];
        line_gain<=extent<36 || remaining<=3 ? 1 : extent<96 || remaining<=10 ? 2 : 3;
    end
    always @(posedge clk) begin
        spark<=sparks[page==1 ? {by[7:1],bx[7:1]} :
            sky_window ? {comet_y,comet_x} : {fy[7:1],fx[7:1]}];
        phase1<=page==1 ? bloom[6:0] : tick[6:0]+fx[9:8]*43+fy[9:8]*61;
        sky_active<=bloom[31] && !bloom[18] && bx<256 && by<256;
        hue<=bloom[17:16];
        ignition<=bloom[6:0]<8 && adx+ady<26 &&
                  (adx<2 || ady<2 || adx+ady<9);
        tile<=tiles[{frame_fx,burst_y[6:2],burst_x[6:2]}];
        subpixel<={burst_y[1:0],burst_x[1:0]};
        lit<=age<(release_fx ? 12 : 16) && hit_x<128 && hit_y<128;
        speck<=(sustain || (release_fx && age<7)) && fleck;
        ribbon_d<=ribbon;
        distant_d<=side_x>34 || hit_y<30 || hit_y>98;
        sweep_d<=sweep_fx;
        ghost_d<=grade==3 ? (miss_mark ? (age<4 ? 2 : 1) : 0) :
                 pieces && age<10 ? (age<4 ? 2 : 1) : 0;
        grade_d<=grade; sustain_d<=sustain; release_d<=release_fx;
        age_d<=age[3:0];
        aura<=from_center<extent && gap<5 && (!braid || (offset>=-54 && offset<54)) ?
              (age<5 && grade<2 && side_x<52 && gap<=2 ? 2 : 1) : 0;
        fan<=y<483 ? ray : 0;
        glyph<=hud[{front,cellno}];
        logo_code<=logo_codes[{ly[6:0],lx[8:4]}];
        scan<=menu ? ui_row : banner ? (y>=560 ? y-568 : hud_y) : ty;
        bitno<=menu ? ui_bit : mini ? hx-hc*10 : hx[3:0];
        enabled<=show;
        small_text<=menu ? ui_style==1 : mini;
        limit0<=page==3 && (ui_base==148 || ui_base==90) ? rank_opacity :
                intro && !stopped && y>=284 && title_opacity!=0 ? title_opacity :
                combo_area && live[3][3:2]!=0 ? live[3][3:2] :
                grade_area && live[3][5:4]!=0 ? live[3][5:4] : 3;
        limit1<=limit0;
        prompt<=page==1 && !stopped && !intro && pad[10] && offset>=-5 && offset<5 && hit_y>=84 && hit_y<100;
        key_x<=offset+5;
        key_y<=rev ? 99-hit_y : hit_y-84;
        key_id<=lane==0 ? 68 : lane==1 ? 70 : lane==2 ? 71 : lane==3 ? 72 : 74;
        // PLAY-only tabular digits reuse ten unused font slots.
        glyph_row<=font[{(page==1 && y1<32 && glyph[6:0]>=48 && glyph[6:0]<=57) ?
                           {1'b1,glyph[5:0]} : glyph[6:0],scan}];
        mini_row<=tiny[{prompt ? key_id : glyph[6:0],prompt ? key_y : scan[3:0]}];
        x1<=x; y1<=y;
        short_u1<=offset_q; short_fy1<=local_y_q[3:0];
        long_u1<=hold_u; long_fy1<=hold_v[3:0];
        sync_d<=sync_c; sync_e<=sync_d; sync_f<=sync_e; sync_g<=sync_f;
        {hs_out,vs_out}<=sync_g[1:0];
    end
    function [11:0] shade(input [11:0] a);
        shade={1'b0,a[11:9],1'b0,a[7:5],1'b0,a[3:1]};
    endfunction
    function [3:0] blend(input [3:0] a,b,input [1:0] alpha);
        reg [5:0] accum;
        begin
            case(alpha)
                0:accum=a*4;
                1:accum=a*3+b;
                2:accum=a+b*3;
                3:accum=b*4;
            endcase
            blend=accum[5:2];
        end
    endfunction
    function [11:0] over(input [11:0] a,b,input [1:0] alpha);
        over={blend(a[11:8],b[11:8],alpha),blend(a[7:4],b[7:4],alpha),blend(a[3:0],b[3:0],alpha)};
    endfunction
    wire [6:0] flare=phase1-spark[6:0];
    wire [11:0] fire=x1<160 ? 12'hff9 : x1<480 ? 12'hf8b : 12'h6ef;
    wire [11:0] bloom_color=hue==0 ? 12'hfc6 : hue==1 ? 12'h6df : 12'hf8b;
    wire trail=spark[7] && phase1>=spark[6:0] && flare<18;
    wire [5:0] beam=fan*live[8][3:1];
    wire [4:0] threshold={x1[0]^y1[0],y1[0],x1[1]^y1[1],y1[1],x1[2]};
    // Gradient in local hold space, independent of tick and FX quality.
    // Fixed screen-space dither softens RGB444 steps. Sample the picture
    // before decorative lines and sparks so they cannot stripe the hold.
    wire [21:0] ramp=z*rate+{threshold,7'b0};
    wire [3:0] fade=(!stem[0] && stem[1]) || ramp>=32768 ? 8 : ramp[15:12];
    // Interpolate from 9EF to 50% neutral EEE over the picture.
    // Constant tables avoid a second multiplier in the video path.
    (* rom_style="distributed" *) reg [3:0] red_mix[0:255],green_mix[0:255],blue_mix[0:255];
    integer f,bg;
    initial for(f=0;f<=8;f=f+1) for(bg=0;bg<16;bg=bg+1) begin
        red_mix[16*f+bg]=((8-f)*18+f*(14+bg)+8)/16;
        green_mix[16*f+bg]=((8-f)*28+f*(14+bg)+8)/16;
        blue_mix[16*f+bg]=((8-f)*30+f*(14+bg)+8)/16;
    end
    wire [3:0] glass_r=red_mix[{fade,bg_in[11:8]}];
    wire [3:0] glass_g=green_mix[{fade,bg_in[7:4]}];
    wire [3:0] glass_b=blue_mix[{fade,bg_in[3:0]}];
    wire [3:0] logo_col=x1[3:0]-(intro ? 4'd0:4'd4);
    wire [1:0] logo_alpha=logo_row[{logo_col,1'b0}+:2];
    wire [9:0] distance1=x1<400 ? 399-x1 : x1-400;
    wire [11:0] award=medal==1 ? 12'hfd6 : 12'h6df;
    // Parallel edges share a 1:4 shear. The cover is a native-resolution
    // window into the existing full-colour song art, no second frame store.
    wire [10:0] u=x1+(y1>>2);
    wire [1:0] choice=live[59][1:0];
    wire [11:0] focus=choice==1 ? 12'h197 : choice==2 ? 12'h17b : 12'hd35;
    wire [1:0] tab_id=u<436 ? 1 : u<490 ? 2 : 0;
    wire [11:0] card_ink=page==3 && live[59][2] ? 12'hfd8 : 12'h8ef;
    wire [9:0] option_y=y1-96, option_x=x1-334;
    wire [3:0] fill=live[15][{option_y[8:6],2'b0}+:4];
    reg [11:0] paint;
    // Keep directional halos for dual play. The solid, actionable strip
    // always shows the same run status on both surfaces and at crossings.
    wire [11:0] core=live[31][1] ? 12'hfff : live[31][0] ? 12'h6cf : 12'hfe8;
    wire [11:0] accent=dual ? (rev_d ? 12'h5de : 12'hfb5) : core;
    always @* begin
        paint=bg_in;
        if(menu) begin
            paint=over(bg_in,u<366 ? 12'h235 : 12'h113,1);
            if(y1<66) paint=over(paint,12'h012,2);
            if(y1>=22 && y1<56 && u>=30 && u<37) paint=card_ink;
            if(y1==65 && x1>=26 && x1<774) paint=12'h457;
            if(y1>=82 && y1<362 && u>=407 && u<783)
                paint=(y1==82 || y1==361 || u==407 || u==782) ? 12'hccd : bg_in;
            if(y1>=370 && y1<446 && u>=382 && u<805) paint=12'h112;
            if(page==0) begin
                if(y1>=171 && y1<276 && u>=78 && u<358)
                    paint=u<84 ? card_ink : u>=287 ? 12'heff : 12'h112;
                if(y1>=378 && y1<438 && u>=382 && u<544) paint=12'hdef;
                if(y1>=370 && y1<446 && u>=382 && u<544 && tab_id==choice) paint=focus;
                if(y1==391 && x1>=42 && x1<254) paint=12'h568;
            end else begin
                if(y1>=370 && y1<446 && u>=382 && u<387) paint=card_ink;
                if(y1==183 && x1>=44 && x1<281) paint=card_ink;
                if(y1>=288 && y1<420 && u>=104 && u<341) paint=12'h112;
                if(y1>=288 && y1<420 && y1[4:0]==0 && u>=104 && u<341) paint=12'h235;
                if(medal!=0 && rank_opacity!=0 && spark[7] && flare<22 && y1>=82 && y1<362 && u>=407 && u<783)
                    paint=flare<4 ? 12'hfff : flare<12 ? award : over(bg_in,award,1);
            end
            if(y1>=456) paint=over(paint,12'h012,2);
            if(y1==456) paint=12'h457;
            if(y1>=480 && y1<577 && u>=714 && u<887)
                paint=u<722 ? card_ink : 12'heff;
        end
        if (dust_d) paint=over(paint,twinkle_d ? 12'hffe : 12'h8cf,twinkle_d ? 2 : 1);
        if (window_d && spark[7] && shell_phase>=spark[6:0] && shell_tail<18)
            paint=over(paint,shell_tail<3 ? 12'hfff : shell_tail<9 ? 12'hfd8 : 12'hf8b,
                       shell_tail<3 ? 3 : shell_tail<9 ? 2 : 1);
        if(settings) begin
            paint=over(bg_in,12'h013,1);
            if(y1<72 || y1>=500) paint=over(bg_in,12'h012,2);
            if(y1==71 || y1==500) paint=12'h57a;
            if(y1>=22 && y1<56 && u>=30 && u<37)paint=12'h8ef;
            if(y1>=96 && y1<480 && ((y1-96)%64)<55 && x1>=88 && x1<710) begin
                paint=12'h112;
                if(((y1-96)>>6)+1==row_choice) begin
                    paint=x1<96 ? 12'hfd7 : x1>=694 ? 12'h257 : 12'h235;
                end
                if(option_x<192 && option_x[3:0]<13 && option_y[5:0]>=23 && option_y[5:0]<32)
                    paint=option_x[7:4]>=fill ? 12'h346 :
                          option_y[8:6]+1==row_choice ? 12'hfd7 : 12'h6de;
            end
        end
        if (page==2) begin
            if(spark[7] && phase1>=spark[6:0] && flare<22)
                paint=flare<4 ? 12'hfff : flare<13 ? fire : over(bg_in,fire,1);
            if(y1>=438 && y1<516) paint=shade(paint);
        end
        if (page==1) begin
            if(intro && title_opacity!=0) begin
                if(x1>=144 && x1<656 && y1>=148 && y1<276)
                    paint=over(bg_in,12'hfff,logo_alpha<title_opacity ? logo_alpha:title_opacity);
                if(y1==330 && distance1<span) paint=over(bg_in,12'hfe9,title_opacity);
            end
            if(quality!=0 && beam>0) paint=over(bg_in,12'hdb9,beam>=32 ? 2'd2 : 2'd1);
            if(quality==2 && far_alpha_d!=0) paint=over(bg_in,far_ink,far_alpha_d);
            if(quality==2 && (core_d || petal_alpha!=0))
                paint=over(bg_in,core_d || white_d ? 12'hffe :
                           live[57][17:16]==1 ? (pink_d ? 12'hfae : 12'h7df) :
                           live[57][17:16]==2 ? (pink_d ? 12'hfd9 : 12'hf7a) :
                           (pink_d ? 12'hf8c : 12'hfc6),
                           core_d ? 2 : petal_alpha);
            if(quality==2 && lift_alpha!=0) paint=over(bg_in,12'hfeb,lift_alpha);
            if(quality!=0 && sky_active && (ignition || trail))
                paint=over(bg_in,ignition || flare<2 ? 12'hffe : bloom_color,
                           ignition || flare<7 ? 2 : 1);
            // Keep the keyboard surface dominant at line intersections.
            if(shimmer!=0) begin
                if(aura!=0 || y1<80 || (veil[0]!=0 && veil[1]!=0))
                    paint=over(bg_in,12'h9cf,1);
                else if(quality==2 && wave_stage!=0)
                    paint=over(bg_in,wave_stage==3 ? 12'hfff :
                               wave_stage==2 ? 12'hfea : 12'hacf,
                               wave_stage==3 && (|bright) ? 3 : wave_stage>=2 ? 2 : shimmer);
                else paint=over(bg_in,12'h9cf,shimmer);
            end
            if(veil[0]!=0) paint=over(paint,12'hec9,veil[0]);
            if(veil[1]!=0) paint=over(paint,12'h7de,veil[1]);
            if(aura!=0 && quality!=0)
                paint=backlit && aura==1 ? shade(paint) : over(paint,accent,aura);
        end
    end

    // Reuse the original integer geometry on four neighbouring texels.
    function [11:0] texel(
        input [11:0] base,glass,line_color,
        input signed [11:0] delta,
        input [11:0] desc,
        input body,top_edge,on_line
    );
        reg [9:0] ax;
        reg [4:0] row,ny,edge_y;
        reg [6:0] bevel;
        reg [2:0] kind;
        reg [1:0] dir;
        reg [11:0] enamel,p;
        reg [6:0] sx,along,across;
        reg arrow;
        begin
            ax=delta<0 ? -delta : delta;
            row=desc[4:0];
            ny=row>12 ? row-12 : 12-row;
            kind=desc[7:5];
            dir=desc[9:8];
            enamel=kind==0 ? 12'h0bf : kind==1 ? 12'h9ef :
                   kind==2 ? 12'hff5 : 12'hf35;
            sx=delta+64;
            along=dir==0 ? 7'd76-sx : dir==1 ? sx-7'd52 :
                  dir==2 ? 7'd24-row : row;
            across=dir[1] ? ax : ny;
            arrow=along>=4 && along<=20 && ((across<=1 && along<=16) ||
                  (along+across>=17 && along+across<=20 && across<=8));
            p=on_line ? line_color : base;
            if(body && ax<=45) begin
                p=glass;
                if(ax==45) p=over(base,12'hfff,1);
                else if(ax==44) p=12'hfff;
                else if(ax==43) p=over(base,12'h112,2);
                else if(ax>=35 && ax<=37) p=over(glass,12'hfff,1);
            end
            // The simultaneous hold key uses both halves of the local
            // head, inside exactly the same rails as the glass above it.
            if(desc[10] && kind==1 && ax<=45) begin
                if(desc[11]) begin
                    if(ny<=5 && ax+ny<=48)
                        p=ny==5 || ax==45 || ax+ny==48 ? 12'hfe6 :
                          ny==4 || ax>=43 || ax+ny>=46 ? 12'hfff :
                          ny==3 || ax==42 ? 12'hff9 : 12'hff5;
                end else if(row>=12 && row<=16)
                    p=ax==45 ? over(base,12'hfff,1) : ax==44 || row==16 ? 12'hfff :
                      ax==43 ? 12'h223 : enamel;
            end
            // A one-texel white liner, then an isolated chevron. DRAG
            // is two rows thinner. Bilinear filtering follows the bevel.
            edge_y=ny+(kind==2);
            bevel=ax+edge_y;
            if(desc[10] && kind!=1 && edge_y<=5 && bevel<=50 && ax<50) begin
                p=12'h223;
                if(bevel==50) p=over(base,12'h112,1);
                if(bevel==49) p=desc[11] ? 12'hfe6 : 12'hdef;
                if(bevel==48) p=12'hfff;
                if(ax<=45 && bevel<=47) p=desc[11] ? 12'hfe6 : 12'h223;
                if(ax<=44 && edge_y<=4 && bevel<=46) p=12'hfff;
                if(ax<=42 && edge_y<=3 && bevel<=44) p=over(enamel,12'hfff,1);
                if(ax<=41 && edge_y<=2) p=enamel;
            end
            if(desc[10] && ax<=10 &&
              ((kind==3 && arrow) || (kind==4 && ax+row>=11 && ax+row<=14 && ax<=8)))
                p=12'hfff;
            texel=p;
        end
    endfunction
    wire [11:0] glass={glass_r,glass_g,glass_b};
    wire signed [11:0] right_x=dx+12'sd1;
    wire [11:0] filtered;
    wire play=page==1;
    wire [11:0] line_full=over(paint,core,line_gain);
    wire [11:0] line_soft=over(paint,core,1);
    wire [11:0] top_core=line_middle[0] ? line_full : line_soft;
    wire [11:0] bottom_core=line_middle[1] ? line_full : line_soft;
    note_aa aa(.clk(clk),.fx(fx1),.fy(fy1),
        .c00(play ? texel(paint,glass,top_core,dx,     note[0],stem[0],cap[0],line_hit[0]) : paint),
        .c10(play ? texel(paint,glass,top_core,right_x,note[0],stem[0],cap[0],line_hit[0]) : paint),
        .c01(play ? texel(paint,glass,bottom_core,dx,     note[1],stem[1],cap[1],line_hit[1]) : paint),
        .c11(play ? texel(paint,glass,bottom_core,right_x,note[1],stem[1],cap[1],line_hit[1]) : paint),
        .rgb(filtered));
    // Screen-space overlays bypass the filter. Delay by the same 3 clocks.
    wire pause_box=stopped && distance1<240 && y1>=199 && y1<401;
    wire diagnostics=play && live[3][9] && !stopped && !intro &&
                     y1>=214 && y1<322 && distance1<310;
    wire mask=play && !stopped && !intro && y1<3;
    // Taper foreground contrast behind the text. In empty regions the
    // background blends with itself, so no panel edges are introduced.
    wire [9:0] score_dx=x1<712 ? 712-x1 : x1-712;
    wire [9:0] combo_dx=x1<400 ? 400-x1 : x1-400;
    wire [10:0] score_r=(score_dx>54 ? score_dx-54 : 0)+y1;
    wire [10:0] combo_r=(combo_dx>34 ? combo_dx-34 : 0)+(y1>>1);
    wire [10:0] hud_r=score_r<combo_r ? score_r : combo_r;
    wire [1:0] shield=!play || stopped || intro ? 0 :
                      hud_r<30 ? 2 : hud_r<54 ? 1 : 0;
    wire [11:0] panel=diagnostics ? (y1==214 || y1==321 ? 12'h5ac : shade(bg_in)) :
        pause_box ?
        (y1==200 || y1==399 ? 12'h579 :
         (y1==268 || y1==269) && distance1<span ? 12'hfe8 : 12'h123) :
        (y1<3 && x1<progress) ? 12'hfff : shade(bg_in);
    // Reveal the entry / results screen on a slanted edge. No audio delay.
    wire wipe_active=reveal!=0 && u>=reveal;
    wire [11:0] curtain=u<reveal+4 ? 12'hcef : u<reveal+23 ? 12'h387 :
                         u<reveal+78 ? 12'h146 : 12'h012;
    reg [2:0] curtain_pipe;
    reg [14:0] overlay1,overlay2,overlay3;
    reg [11:0] fx1_color,fx2_color,fx3_color;
    reg [1:0] glimmer;
    always @(posedge clk)
        glimmer<=sustain && age>=5 && gap<=1 && side_x<39 ?
                  (breathe>=4 ? 1 : 0) : 0;
    // Good sheds outer flecks. A new head stays legible under the burst.
    wire [1:0] burst_alpha=!lit || (grade_d==1 && distant_d) ? 0 :
        quality==0 && flash>1 ? 1 : flash;
    wire [1:0] impact_alpha=grade_d>=2 ? ghost_d :
        sweep_d ? (age_d<6 ? 2 : 1) :
        speck && quality!=0 ? (release_d && age_d>=3 ? 1 : 2) :
        ribbon_d ? 1 : glimmer>burst_alpha ? glimmer : burst_alpha;
    wire occupied=note[0][10] || note[1][10];
    wire [1:0] hit_alpha=occupied && impact_alpha>1 ? 1 :
        grade_d==1 && impact_alpha>1 ? (age_d<4 ? 2 : 1) : impact_alpha;
    wire [11:0] hit_color=grade_d==3 ? 12'hc9a :
        grade_d==2 ? 12'hd46 : grade_d==1 ? 12'h6bf :
        sweep_d ? (age_d<5 ? 12'hfff : 12'hf9b) : ribbon_d ? 12'hf57 :
        speck || (release_d && age_d<5) ? 12'hffe :
        sustain_d ? 12'hfe9 : flash==3 ? 12'hffc : 12'hfe9;
    wire [11:0] painted_base=overlay3[14] ? overlay3[11:0] :
                        stopped ? shade(filtered) :
                        over(filtered,fx3_color,overlay3[13:12]);
    wire [11:0] painted=painted_base;
    reg [11:0] ink,ink2,ink3;
    reg [3:0] col;
    reg is_mini,draw_text;
    reg [1:0] alpha2,alpha3;
    wire [1:0] alpha=is_mini ? mini_row[{col,1'b0}+:2] : glyph_row[{col,1'b0}+:2];
    always @(posedge clk) begin
        fx1_color<=shield!=0 ? bg_in : hit_color; fx2_color<=fx1_color; fx3_color<=fx2_color;
        curtain_pipe<={curtain_pipe[1:0],wipe_active};
        overlay1<={wipe_active || mask || pause_box || diagnostics, shield!=0 ? shield : play ? hit_alpha : 2'b0, wipe_active ? curtain : panel};
        overlay2<=overlay1; overlay3<=overlay2;
        col<=prompt ? key_x : bitno;
        is_mini<=small_text || prompt;
        draw_text<=prompt || (enabled && (!small_text || scan<16));
        case (prompt ? 3'd4 : glyph[10:8])
            1: ink<=12'hfe9;
            2: ink<=12'h9ef;
            3: ink<=12'hfaa;
            4: ink<=menu ? 12'hbcd : 12'hccc;
            6: ink<=12'h123;
            default: ink<=12'hfff;
        endcase
        ink2<=ink; ink3<=ink2;
        alpha2<=draw_text ? (alpha<limit1 ? alpha:limit1) : 0; alpha3<=alpha2;
        if(!sync_g[2] || !ready) rgb<=0;
        else rgb<=curtain_pipe[2] ? painted : over(painted,ink3,alpha3);
    end
endmodule

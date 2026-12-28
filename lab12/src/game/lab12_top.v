`timescale 1ns / 1ps

module lab12_top (
    input  wire        clk_100m,
    input  wire        cpu_resetn,

    input  wire [15:0] SW,
    input  wire        btnc,
    output wire [5:0] night_rgb,
    output wire [15:0] LED,
    output wire [7:0]  An,
    output wire [7:0]  F,

    output wire [3:0]  vga_r,
    output wire [3:0]  vga_g,
    output wire [3:0]  vga_b,
    output wire        vga_hs,
    output wire        vga_vs,

    input  wire        PS2_CLK,
    input  wire        PS2_DAT,
    input  wire        ACL_MISO,
    output wire        ACL_MOSI,
    output wire        ACL_SCLK,
    output wire        ACL_CSN,

    output wire        AUD_PWM,
    output wire        uart_txd,
    output wire SD_RESET,SD_SCK,SD_CMD,SD_CS,
    input wire SD_MISO,
`ifdef USE_DDR
    inout  wire [12:0] ddr2_addr,
    inout  wire [2:0]  ddr2_ba,
    inout  wire        ddr2_ras_n,
    inout  wire        ddr2_cas_n,
    inout  wire        ddr2_we_n,
    inout  wire [0:0]  ddr2_ck_p,
    inout  wire [0:0]  ddr2_ck_n,
    inout  wire [0:0]  ddr2_cke,
    inout  wire [0:0]  ddr2_cs_n,
    inout  wire [1:0]  ddr2_dm,
    inout  wire [0:0]  ddr2_odt,
    inout  wire [15:0] ddr2_dq,
    inout  wire [1:0]  ddr2_dqs_p,
    inout  wire [1:0]  ddr2_dqs_n,
`endif
    output wire        AUD_SD
);

    wire clk40, clk200, locked;
    clk_gen clocks(.clk_in(clk_100m),.clk40(clk40),.clk200(clk200),.locked(locked));
    wire arst = ~cpu_resetn || !locked;
    reg  [2:0] rst_sync = 3'b111;
    always @(posedge clk40 or posedge arst) begin
        if (arst) rst_sync <= 3'b111;
        else      rst_sync <= {rst_sync[1:0], 1'b0};
    end
    // Synchronous assertion and release at all BRAM control registers.
    reg rst = 1'b1;
    always @(posedge clk40) rst <= rst_sync[2];
    (* ASYNC_REG="TRUE" *) reg [2:0] ext_sw_meta = 3'b000, ext_sw = 3'b000;
    always @(posedge clk40) begin
        if (rst) begin ext_sw_meta <= 0; ext_sw <= 0; end
        else begin ext_sw_meta <= {SW[13],SW[12],SW[11]}; ext_sw <= ext_sw_meta; end
    end

    wire [31:0] imemaddr;
    wire [31:0] instr;
    wire        imemclk;

    wire [31:0] dmemaddr;
    wire [31:0] dmemdataout;
    wire [31:0] dmemdatain;
    wire        dmemrdclk;
    wire        dmemwrclk;
    wire [2:0]  dmemop;
    wire        dmemwe;
    wire [31:0] dbgdata;

    reg [31:0] ms;
    reg [31:0] cycles;
    always @(posedge clk40) begin
        if(rst) cycles<=0;
        else cycles<=cycles+1'b1;
    end
    reg [15:0] ms_cnt;

    wire        axi_sel   = (dmemaddr[31:20] == 12'h00A);
    wire        axi_stall;
    assign axi_stall = 1'b0;
    wire [31:0] axi_rdata;
    wire [3:0]  axi_led;

    rv32ip u_cpu (
        .clock      (clk40),
        .reset      (rst),
        .imemaddr   (imemaddr),
        .imemdataout(instr),
        .imemclk    (imemclk),
        .dmemaddr   (dmemaddr),
        .dmemdataout(dmemdataout),
        .dmemdatain (dmemdatain),
        .dmemrdclk  (dmemrdclk),
        .dmemwrclk  (dmemwrclk),
        .dmemop     (dmemop),
        .dmemwe     (dmemwe),
        .mtime      (ms),
        .mem_stall  (axi_stall),
        .dbgdata    (dbgdata)
    );

    imem64 #(
        .INIT_FILE("main.hex")
    ) u_imem (
        .clock  (clk40),
        .address(imemaddr[15:2]),
        .q      (instr)
    );

    wire dmem_sel = (dmemaddr[31:20] == 12'h001);
    wire [31:0] dmem_rdata;

    dmem128 #(
        .WORDS(12288),
        .INIT_FILE("main_d.hex")
    ) u_dmem (
        .addr   (dmemaddr),
        .dataout(dmem_rdata),
        .datain (dmemdatain),
        .rdclk  (~clk40),
        .wrclk  (clk40),
        .memop  (dmemop),
        .we     (dmemwe & dmem_sel)
    );

    axil_bridge u_axi (
        .clk   (clk40),
        .reset (rst),
        .sel   (axi_sel),
        .we    (dmemwe),
        .addr  (dmemaddr),
        .wdata (dmemdatain),
        .memop (dmemop),
        .stall (),
        .rdata (axi_rdata),
        .led   (axi_led)
    );

    wire text_sel = (dmemaddr[31:16] == 16'h0020);
    wire ctrl_sel = (dmemaddr[31:16] == 16'h0021);
    wire kbd_sel  = (dmemaddr[31:16] == 16'h0030);
    wire tim_sel  = (dmemaddr[31:16] == 16'h0031);
    wire aud_sel  = (dmemaddr[31:16] == 16'h0033);
    wire gfx_sel  = (dmemaddr[31:16] == 16'h0035);
    wire ddr_sel  = (dmemaddr[31:5] == (32'h00370000 >> 5));
    wire [31:0] ddr_rdata;
    wire sd_sel   = (dmemaddr[31:16] == 16'h0036);
    wire ext_sel  = (dmemaddr[31:6] == 26'h0E000);
    reg  [9:0] hit_delta;
    reg        hit_delta_strobe;
    always @(posedge clk40) begin
        if (rst) begin hit_delta <= 0; hit_delta_strobe <= 0; end
        else begin
            hit_delta_strobe <= 0;
            if (dmemwe && ext_sel && dmemaddr[5:2] == 4'h0) begin
                hit_delta <= dmemdatain[9:0];
                hit_delta_strobe <= 1;
            end
        end
    end
    wire fb_sel   = (dmemaddr[31:20] == 12'h008);
    wire io_sel   = (dmemaddr[31:20] == 12'h00F);

    reg  [11:0] cursor_reg;      
    reg         mode;            

    wire [4:0]  cursor_row = cursor_reg[11:7];
    wire [6:0]  cursor_col = cursor_reg[6:0];

    always @(posedge clk40) begin
        if (rst) begin
            cursor_reg <= 12'd0;
            mode       <= 1'b0;
        end
        else if (dmemwe && ctrl_sel) begin
            if (dmemaddr[3:0] == 4'h0)
                cursor_reg <= dmemdatain[11:0];
            else if (dmemaddr[3:0] == 4'h4)
                mode <= dmemdatain[0];
        end
    end

    wire        text_we    = dmemwe && text_sel && (dmemaddr[11:0] < 12'd2240);
    wire [11:0] text_waddr = dmemaddr[11:0];
    wire [7:0]  text_wdata = dmemdatain[7:0];

    wire [9:0] h_addr;
    wire [9:0] v_addr;
    wire       valid;
    wire       hsync;
    wire       vsync;

    vga_ctrl u_vga (
        .pclk    (clk40),
        .reset   (rst),
        .vga_data(12'h000),
        .h_addr  (h_addr),
        .v_addr  (v_addr),
        .hsync   (hsync),
        .vsync   (vsync),
        .valid   (valid),
        .vga_r   (),
        .vga_g   (),
        .vga_b   ()
    );

    wire [11:0] text_vga_data;
    wire        text_hs, text_vs;

    char_disp #(
        .COLS  (70),
        .ADDR_W(12)
    ) u_text (
        .pclk      (clk40),
        .rst       (rst),
        .h_addr    (h_addr>80 && h_addr<=720 ? h_addr-10'd80 : 10'd0),
        .v_addr    (v_addr[8:0]-9'd60),
        .hsync     (hsync),
        .vsync     (vsync),
        .valid     (valid && h_addr>80 && h_addr<=720 && v_addr>=60 && v_addr<540),
        .cursor_row(cursor_row),
        .cursor_col(cursor_col),
        .top_row   (5'd0),
        .wclk      (clk40),
        .we        (text_we),
        .waddr     (text_waddr),
        .wdata     (text_wdata),
        .vga_hs    (text_hs),
        .vga_vs    (text_vs),
        .vga_data  (text_vga_data)
    );

    wire [11:0] g_rgb;
    wire g_hs2, g_vs2, pending;
    wire [31:0] frame_count;
    wire [4:0] key_lights;
    wire [9:0] pixel_x=valid ? h_addr-10'd1 : 10'd0;
    wire [15:0] background;
    wire dim,calib,loaded,underrun;
`ifdef USE_DDR
    
// Expanded ddr_link.vh
    wire sys_rst_n=cpu_resetn && locked;
    wire ui_clk,ui_clk_sync_rst;
    wire aresetn=!ui_clk_sync_rst;
    wire [26:0] awaddr,araddr;
    wire [7:0] arlen;
    wire [63:0] wdata,dram_rdata;
    wire awvalid,awready,wvalid,wready,bvalid,bready;
    wire arvalid,arready,rvalid,rready,rlast;
    wire [1:0] bresp,rresp;
    mig_7series_0 u_mig (
        .ddr2_addr(ddr2_addr), .ddr2_ba(ddr2_ba),
        .ddr2_ras_n(ddr2_ras_n), .ddr2_cas_n(ddr2_cas_n), .ddr2_we_n(ddr2_we_n),
        .ddr2_ck_p(ddr2_ck_p), .ddr2_ck_n(ddr2_ck_n),
        .ddr2_cke(ddr2_cke), .ddr2_cs_n(ddr2_cs_n),
        .ddr2_dm(ddr2_dm), .ddr2_odt(ddr2_odt),
        .ddr2_dq(ddr2_dq), .ddr2_dqs_p(ddr2_dqs_p), .ddr2_dqs_n(ddr2_dqs_n),
        .sys_clk_i(clk200), .sys_rst(sys_rst_n), .aresetn(aresetn),
        .ui_clk(ui_clk), .ui_clk_sync_rst(ui_clk_sync_rst),
        .mmcm_locked(), .init_calib_complete(calib),
        .s_axi_awid(6'd0), .s_axi_awaddr(awaddr), .s_axi_awlen(8'd0),
        .s_axi_awsize(3'd3), .s_axi_awburst(2'b01), .s_axi_awlock(1'b0),
        .s_axi_awcache(4'd0), .s_axi_awprot(3'd0), .s_axi_awqos(4'd0),
        .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(8'hFF), .s_axi_wlast(1'b1),
        .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bid(), .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_arid(6'd0), .s_axi_araddr(araddr), .s_axi_arlen(arlen),
        .s_axi_arsize(3'd3), .s_axi_arburst(2'b01), .s_axi_arlock(1'b0),
        .s_axi_arcache(4'd0), .s_axi_arprot(3'd0), .s_axi_arqos(4'd0),
        .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rid(), .s_axi_rdata(dram_rdata), .s_axi_rresp(rresp), .s_axi_rlast(rlast),
        .s_axi_rvalid(rvalid), .s_axi_rready(rready)
    );


    frame_store frames(.ui(ui_clk),.reset_ui(ui_clk_sync_rst),.calib(calib),
        .pixel(clk40),.rst(rst),.valid(valid),.vs(vsync),.dim(dim),
        .x(pixel_x),.y(v_addr),.bg(background),.loaded(loaded),.underrun(underrun),
        .awaddr(awaddr),.araddr(araddr),.wdata(wdata),.arlen(arlen),
        .cpu_wr(ddr_sel && dmemwe),.cpu_index(dmemaddr[4:2]),
        .cpu_data(dmemdatain),.cpu_out(ddr_rdata),
        .awvalid(awvalid),.wvalid(wvalid),.arvalid(arvalid),
        .bready(bready),.rready(rready),.awready(awready),.wready(wready),
        .bvalid(bvalid),.arready(arready),.rvalid(rvalid),.rlast(rlast),
        .bresp(bresp),.rresp(rresp),.rdata(dram_rdata));



`else
    assign ddr_rdata=0;
    wire [63:0] raw;
    wire [14:0] texaddr=v_addr[9:2]*200+pixel_x[9:2];
    cover_rom texture(clk40,texaddr,pixel_x[1:0],v_addr[1:0],dim,raw);
    assign background=raw[15:0];
    assign calib=0;
    assign loaded=1;
    assign underrun=0;
`endif
    wire          stage_commit;
    wire [31:0]   fw0, fw1, fw2;
    wire [1:0]    burst_page, burst_quality;
    reg           motion_event;
    reg  [31:0]   motion_event_ms;
    reg  [1:0]    motion_page_d;
    wire adxl_valid, adxl_timeout, adxl_sample_valid;
    wire signed [15:0] adxl_x, adxl_y, adxl_z;
    wire signed [7:0] motion_ox, motion_oy;
    wire motion_trigger, motion_calibrated, motion_armed;
    wire [7:0] motion_count;
    stage_video u_stage (
        .clk(clk40), .rst(rst), .x_in(pixel_x),.bg_pixel(background),.dim(dim), .y_in(v_addr),
        .valid(valid), .hs(hsync), .vs(vsync),
        .wr(dmemwe && gfx_sel), .addr(dmemaddr[12:2]), .data(dmemdatain),
        .pending(pending), .frame_count(frame_count), .keys(key_lights),
        .rgb(g_rgb), .hs_out(g_hs2), .vs_out(g_vs2),
        .commit(stage_commit), .fw0(fw0), .fw1(fw1), .fw2(fw2),
        .burst_page(burst_page), .burst_quality(burst_quality),
        .motion_x(motion_ox), .motion_y(motion_oy), .motion_event(motion_event),
        .motion_on(ext_sw[1] && motion_calibrated && adxl_valid && !adxl_timeout)
    );

    wire [7:0] ps2_data;
    wire       ps2_ready;
    wire       ps2_next;

    reg [39:0] kbd_mem [0:63];
    reg [5:0]  kbd_wptr, kbd_rptr;
    reg [6:0]  kbd_count;

    wire kbd_full  = (kbd_count == 7'd64);
    wire kbd_empty = (kbd_count == 7'd0);
    wire kbd_push  = ps2_ready && !kbd_full;
    wire leaving;
    wire [4:0] fade;
    hoshi_reboot #(.STEP_BITS(19)) leave_game(clk40,rst,kbd_push,ps2_data,2'b00,leaving,fade);
    wire kbd_pop   = dmemwe && kbd_sel && (dmemaddr[3:0] == 4'hC);

    always @(posedge clk40) begin
        if (rst) begin
            kbd_wptr  <= 6'd0;
            kbd_rptr  <= 6'd0;
            kbd_count <= 7'd0;
        end
        else begin
            if (kbd_push) begin
                kbd_mem[kbd_wptr] <= {ms, ps2_data};
                kbd_wptr          <= kbd_wptr + 6'd1;
            end
            if (kbd_pop && !kbd_empty)
                kbd_rptr <= kbd_rptr + 6'd1;

            case ({kbd_push, kbd_pop && !kbd_empty})
                2'b10:   kbd_count <= kbd_count + 7'd1;
                2'b01:   kbd_count <= kbd_count - 7'd1;
                default: kbd_count <= kbd_count;
            endcase
        end
    end

    assign ps2_next = ~(ps2_ready && !kbd_full);

    ps2_keyboard u_ps2 (
        .clk      (clk40),
        .clrn     (~rst),
        .ps2_clk  (PS2_CLK),
        .ps2_data (PS2_DAT),
        .data     (ps2_data),
        .ready    (ps2_ready),
        .nextdata_n(ps2_next),
        .overflow (),
        .sampling ()
    );

    wire [7:0]  kbd_rd_code = kbd_mem[kbd_rptr][7:0];
    wire [31:0] kbd_rd_ts   = kbd_mem[kbd_rptr][39:8];

    always @(posedge clk40) begin
        if (rst) begin
            ms     <= 32'd0;
            ms_cnt <= 15'd0;
        end
        else if (ms_cnt == 16'd39999) begin
            ms     <= ms + 32'd1;
            ms_cnt <= 15'd0;
        end
        else begin
            ms_cnt <= ms_cnt + 15'd1;
        end
    end

    wire [31:0] audio_song_ms;
    wire [9:0]  audio_step;
    wire        audio_run;

    reg  [9:0]  audio_loop;
    wire        audio_start = dmemwe && aud_sel && (dmemaddr[15:0] == 16'h0000) && dmemdatain[0];
    wire        audio_stop  = dmemwe && aud_sel && (dmemaddr[15:0] == 16'h0000) && dmemdatain[1];
    wire        audio_wr    = dmemwe && aud_sel && (dmemaddr[15:12] >= 4'h1)
                              && (dmemaddr[15:12] <= 4'h3);
    wire [1:0]  audio_ch    = dmemaddr[13:12] - 2'd1;
    wire [9:0]  audio_wr_step = dmemaddr[11:2];

    always @(posedge clk40) begin
        if (rst) audio_loop <= 10'd512;
        else if (dmemwe && aud_sel && (dmemaddr[15:0] == 16'h0004))
            audio_loop <= dmemdatain[9:0];
    end

    wire pcm_pop,pcm_fault,pcm_available,pcm_on,pwm;
    wire cal_tone_active, cal_pwm;
    wire [31:0] sd_rdata, performance;
    wire [13:0] buffered_samples;
    wire signed [15:0] pcm_data;
    assign SD_RESET=1'b0;
    assign AUD_PWM = cal_tone_active && !leaving ? (cal_pwm ? 1'bz : 1'b0) : (pwm ? 1'bz : 1'b0);
    sd_stream u_sd(.clk(clk40),.rst(rst || fade[4]),.wr(sd_sel && dmemwe && fade<12),
        .addr(dmemaddr[10:0]),.data(dmemdatain),.rdata(sd_rdata),
        .cs_n(SD_CS),.sck(SD_SCK),.mosi(SD_CMD),.miso(SD_MISO),
        .pop(pcm_pop),.sample(pcm_data),.fault(pcm_fault),.buffered(pcm_available),.used(buffered_samples));
    wire [14:0] hit_keys=(dmemwe && aud_sel && dmemaddr[15:0]==16'h14) ? dmemdatain[14:0] : 0;
    // Keep the FIFO and SD reader live. Only the consumer clock is held.
    reg audio_paused;
    wire pause_write=dmemwe && aud_sel && dmemaddr[15:0]==16'h0018;
    always @(posedge clk40)
        if(rst || audio_start || audio_stop) audio_paused<=0;
        else if(pause_write) audio_paused<=dmemdatain[0];
    wire [31:0] cal_t0;
    wire [31:0] cal_state;
    wire cal_start = dmemwe && ext_sel && dmemaddr[5:2] == 4'd1 && dmemdatain[0];
    wire cal_stop  = dmemwe && ext_sel && dmemaddr[5:2] == 4'd1 && dmemdatain[1];
    cal_click u_cal(.clk(clk40),.rst(rst),.ms(ms),.start(cal_start),.stop(cal_stop),
        .mode(mode),.audio_run(audio_run),.audio_paused(audio_paused),
        .t0(cal_t0),.state(cal_state),.cal_tone_active(cal_tone_active),.cal_pwm(cal_pwm));
    play_stats perf(.clk(clk40),.rst(rst),.vs(vsync),.start(audio_start),
        .running(audio_run),.paused(audio_paused),.pending(pending),
        .wr(gfx_sel && dmemwe),.addr(dmemaddr[12:2]),.data(dmemdatain),
        .song_ms(audio_song_ms),.level(buffered_samples),.pcm_on(pcm_on),
        .pop(pcm_pop),.video_fault(underrun),.key_pop(kbd_pop && !kbd_empty),
        .key_age(ms-kbd_rd_ts),.result(performance));
    audio_synth u_audio (.exit_fade(fade),
        .paused(audio_paused),
        .pcm_select(dmemdatain[2]),.pcm_on(pcm_on),.pcm_pop(pcm_pop),
        .pcm_fault(pcm_fault),.pcm_available(pcm_available),.pcm_data(pcm_data),.hits(hit_keys),
        .clk        (clk40),
        .rst        (rst),
        .wr_en      (audio_wr || (dmemwe && aud_sel && dmemaddr[15:0]==16'h001c)),
        .wr_ch      (audio_ch),
        .wr_step    (audio_wr_step),
        .wr_data    (dmemdatain),
        .start_pulse(audio_start),
        .stop_pulse (audio_stop),
        .loop_len   (audio_loop),
        .song_ms    (audio_song_ms),
        .cur_step   (audio_step),
        .run        (audio_run),
        .aud_pwm    (pwm),
        .aud_sd     (AUD_SD)
    );

    reg [31:0] debug_reg;
    reg [7:0]  sim_char;
    reg [1:0]  btn_sync;
    reg [15:0] btn_cnt;
    reg        btn_level;
    reg        btn_level_d;

    always @(posedge clk40) begin
        if (rst) begin
            debug_reg   <= 32'd0;
            sim_char    <= 8'd0;
            btn_sync    <= 2'b00;
            btn_cnt     <= 16'd0;
            btn_level   <= 1'b0;
            btn_level_d <= 1'b0;
        end
        else begin
            if (dmemwe && io_sel && (dmemaddr[3:0] == 4'h4))
                debug_reg <= dmemdatain;
            if (dmemwe && io_sel && (dmemaddr[3:0] == 4'hC))
                sim_char <= dmemdatain[7:0];

            btn_sync <= {btn_sync[0], btnc};
            if (btn_sync[1] != btn_level) begin
                if (btn_cnt == 16'd39999) begin
                    btn_level   <= btn_sync[1];
                    btn_cnt     <= 16'd0;
                    btn_level_d <= btn_level;
                end
                else begin
                    btn_cnt <= btn_cnt + 16'd1;
                end
            end
            else begin
                btn_cnt     <= 16'd0;
                btn_level_d <= btn_level;
            end
        end
    end

    wire btn_press = btn_level & ~btn_level_d;

    // USB serial trigger for the optional PC soundtrack.
    uart_tx #(.DIV(346)) u_tx (.clk(clk40), .reset(rst),
        .start(audio_start || audio_stop || pause_write),
        .data(pause_write ? (dmemdatain[0] ? 8'h51 : 8'h52) : !audio_start ? 8'h53 :
            dmemdatain[5:3]==0 ? 8'h50 : {5'b00110,dmemdatain[5:3]}),
        .busy(), .txd(uart_txd));
`ifdef USE_DDR
    // Only the LED copy crosses into clk40. The memory controller keeps its
    // native calibration signal. No combinational logic precedes the first FF.
    (* ASYNC_REG="TRUE" *) reg [1:0] lamp_calib_sync = 2'b00;
    always @(posedge clk40) lamp_calib_sync <= {lamp_calib_sync[0],calib};
    wire lamp_calib=lamp_calib_sync[1];
`else
    wire lamp_calib=calib;
`endif
    wire [15:0] debug_led = mode ? {audio_run,frame_count[5],pending,lamp_calib,loaded,underrun,pcm_on,pcm_fault,3'b0,key_lights}
                      : {axi_led, dbgdata[11:0]};   

    wire [31:0] panel_digits;
    wire [7:0] panel_blank;
    wire [15:0] ruler_lamps;
    wire [3:0] ruler_level;
    wire [15:0] burst_lamps;
    wire [3:0] burst_level;
    wire [23:0] burst_rgb;
    burst_lights u_burst(.clk(clk40),.rst(rst),.commit(stage_commit),
        .page(burst_page),.quality(burst_quality),.enable(ext_sw[0]),
        .run(audio_run),.paused(audio_paused),.start(audio_start),.ms(ms),
        .fw0(fw0),.fw1(fw1),.fw2(fw2),
        .lamps(burst_lamps),.level(burst_level),.rgb(burst_rgb),.count());
    timing_ruler u_ruler(.clk(clk40),.rst(rst),.strobe(hit_delta_strobe),
        .delta(hit_delta),.enable(ext_sw[2]),.start(audio_start),
        .run(audio_run),.paused(audio_paused),.ms(ms),
        .lamps(ruler_lamps),.level(ruler_level));
    concert_lights u_concert(.clk(clk40),.rst(rst),.mode(mode),
        .run(audio_run),.paused(audio_paused),.start(audio_start),.part(dmemdatain[5:3]),
        .song_ms(audio_song_ms),.score(debug_reg),.hits(hit_keys),.switches(SW[15:14]),
        .debug_led(debug_led),.ruler_lamps(ruler_lamps),.ruler_level(ruler_level),
        .burst_lamps(burst_lamps),.burst_level(burst_level),.burst_rgb(burst_rgb),
        .lamps(LED),.rgb(night_rgb),
        .display(panel_digits),.blank(panel_blank));
    // ADXL362 + zero/filter/trigger only for SW12; the CPU never waits on it.
    adxl362_spi u_adxl(.clk(clk40),.rst(rst),.enable(ext_sw[1]),.ms(ms),
        .miso(ACL_MISO),.mosi(ACL_MOSI),.sclk(ACL_SCLK),.csn(ACL_CSN),
        .valid(adxl_valid),.timeout(adxl_timeout),.sample_valid(adxl_sample_valid),
        .sample_x(adxl_x),.sample_y(adxl_y),.sample_z(adxl_z));
    motion_filter u_motion(.clk(clk40),.rst(rst),.enable(ext_sw[1]),
        .valid(adxl_valid),.timeout(adxl_timeout),.sample_valid(adxl_sample_valid),
        .sample_x(adxl_x),.sample_y(adxl_y),.sample_z(adxl_z),.ms(ms),
        .offset_x(motion_ox),.offset_y(motion_oy),.trigger(motion_trigger),
        .trigger_count(motion_count),.calibrated(motion_calibrated),.armed(motion_armed));
    always @(posedge clk40) begin
        if (rst || !ext_sw[1] || !mode || !motion_calibrated || !adxl_valid || adxl_timeout) begin
            motion_event <= 1'b0;
            motion_event_ms <= 32'd0;
            motion_page_d <= 2'd0;
        end
        else begin
            motion_page_d <= burst_page;
            if (motion_trigger && (burst_page == 0 || burst_page == 3) && burst_page == motion_page_d) begin
                motion_event <= 1'b1;
                motion_event_ms <= ms;
            end
            else if (motion_event &&
                     ((ms - motion_event_ms) >= 32'd800 ||
                      burst_page != motion_page_d))
                motion_event <= 1'b0;
        end
    end
    disp_mux #(
        .SCAN_DIV(40_000)
    ) u_disp (
        .clk  (clk40),
        .rst  (rst),
        .disp (panel_digits),
        .blank(panel_blank),
        .dp   (8'h00),
        .An   (An),
        .F    (F)
    );

    reg [31:0] rdata;
    always @(*) begin
        rdata = 32'h00000000;
        if (dmem_sel) begin
            rdata = dmem_rdata;
        end
        else if (ctrl_sel) begin
            if (dmemaddr[3:0] == 4'h0)      rdata = {20'd0, cursor_reg};
            else if (dmemaddr[3:0] == 4'h4) rdata = {31'd0, mode};
        end
        else if (kbd_sel) begin
            if (dmemaddr[3:0] == 4'h0)      rdata = {25'd0, kbd_count};
            else if (dmemaddr[3:0] == 4'h4) rdata = {24'd0, kbd_rd_code};
            else if (dmemaddr[3:0] == 4'h8) rdata = kbd_rd_ts;
        end
        else if (tim_sel) begin
            if (dmemaddr[3:0] == 4'h0)      rdata = ms;
            else if (dmemaddr[3:0] == 4'h4) rdata = cycles;
        end
        else if (ddr_sel) rdata=ddr_rdata;
        else if (sd_sel) rdata=sd_rdata;
        else if (ext_sel) begin
            if (dmemaddr[5:2] == 4'd2) rdata = cal_state;
            else if (dmemaddr[5:2] == 4'd3) rdata = cal_t0;
            else if (dmemaddr[5:2] == 4'd4)
                rdata = {16'd0, motion_count, 5'd0, adxl_timeout,
                         motion_calibrated, adxl_valid};
        end
        else if (aud_sel) begin
            if (dmemaddr[3:0] == 4'h8)      rdata = audio_song_ms;
            else if (dmemaddr[3:0] == 4'hC) rdata = {22'd0, audio_step};
            else if (dmemaddr[3:0] == 4'h0) rdata = {31'd0, audio_run};
        end
        else if (gfx_sel) begin
            if (dmemaddr[12:5] == 8'h08) rdata=performance;
            if (dmemaddr[11:0] == 12'h004) rdata = {31'b0,pending};
            if (dmemaddr[11:0] == 12'h00C) rdata = frame_count;
        end
        else if (io_sel) begin
            if (dmemaddr[3:0] == 4'h0)      rdata = {16'd0, SW};
            else if (dmemaddr[3:0] == 4'h8) rdata = {30'd0, btn_press, btn_level};
        end
        else if (axi_sel) begin
            rdata = axi_rdata;
        end
        else if (fb_sel) begin
            rdata = 32'h00000000;   
        end
    end

    assign dmemdataout = rdata;

    hoshi_fade transition(clk40, fade, mode ? g_rgb[11:0] : text_vga_data[11:0],
        mode ? g_hs2 : text_hs, mode ? g_vs2 : text_vs, {vga_r,vga_g,vga_b},vga_hs,vga_vs);

endmodule

`timescale 1ns / 1ps
//=====================================================================
//  audio_synth : 3-channel chiptune synth + 8-bit PWM output
//
//  Ch0 square, Ch1 triangle, Ch2 noise.  Each pattern word is
//      {inc[23:0], vol[7:0]}
//  where inc is the 24-bit phase increment at 48 kHz:
//      freq = inc * 48000 / 2^24
//  The CPU writes 1024 steps per channel; the sequencer advances every
//  312.5 ms (one beat at 192 BPM) and loops at loop_len.
//
//  song_ms is the authoritative song clock.  It is reset by start_pulse
//  and increments once per 48 samples (48 kHz / 48 = 1 kHz).
//=====================================================================
module audio_synth (
    input wire [4:0] exit_fade,
    input  wire        clk,
    input  wire        rst,

    // CPU pattern / control interface
    input  wire        wr_en,
    input  wire [1:0]  wr_ch,
    input  wire [9:0]  wr_step,
    input  wire [31:0] wr_data,
    input  wire        start_pulse,
    input  wire        stop_pulse,
    input  wire        paused,
    input  wire [9:0]  loop_len,
    input  wire pcm_select,pcm_fault,pcm_available,
    input  wire signed [15:0] pcm_data,
    output wire pcm_pop,pcm_on,
    input  wire [14:0] hits,

    output reg  [31:0] song_ms,
    output wire [9:0]  cur_step,
    output wire        run,
    output reg         aud_pwm,
    output wire        aud_sd
);

    localparam integer CLK_HZ       = 40_000_000;
    localparam integer SAMPLE_HZ    = 48_000;
    localparam integer STEP_SAMPLES = 15_000;   // 312.5 ms at 48 kHz (8th note @ 96 BPM)

    //-----------------------------------------------------------------
    // Pattern RAM: one simple-dual-port BRAM per channel
    //-----------------------------------------------------------------
    (* ram_style = "block" *) reg [31:0] pat0 [0:1023];
    (* ram_style = "block" *) reg [31:0] pat1 [0:1023];
    (* ram_style = "block" *) reg [31:0] pat2 [0:1023];

    reg [9:0]  step;

    always @(posedge clk) begin
        if (wr_en) begin
            case (wr_ch)
                2'd0: pat0[wr_step] <= wr_data;
                2'd1: pat1[wr_step] <= wr_data;
                2'd2: pat2[wr_step] <= wr_data;
                default: ;
            endcase
        end
    end

    //-----------------------------------------------------------------
    // 48 kHz sample tick from the 40 MHz clock
    //-----------------------------------------------------------------
    reg  [31:0] sample_acc;
    wire        sample_tick = !paused && (sample_acc + SAMPLE_HZ >= CLK_HZ);

    always @(posedge clk) begin
        if (rst)
            sample_acc <= 32'd0;
        else if (paused)
            sample_acc <= sample_acc;
        else if (sample_tick)
            sample_acc <= sample_acc + SAMPLE_HZ - CLK_HZ;
        else
            sample_acc <= sample_acc + SAMPLE_HZ;
    end

    //-----------------------------------------------------------------
    // run / stop, song clock and step sequencer
    //-----------------------------------------------------------------
    reg        running;
    reg [5:0]  ms_div;
    reg [13:0] step_cnt;
    reg        load;
    reg [23:0] inc0, inc1, inc2;
    reg [7:0]  vol0, vol1, vol2;
    reg [23:0] phase0, phase1, phase2;
    reg [7:0]  env0, env1, env2;
    reg [15:0] lfsr;

    assign run      = running;
    assign cur_step = step;
    assign aud_sd   = 1'b1;

    wire [9:0] step_end = (loop_len == 10'd0) ? 10'd1023 : (loop_len - 10'd1);

    always @(posedge clk) begin
        if (rst) begin
            running    <= 1'b0;
            step       <= 10'd0;
            step_cnt   <= 14'd0;
            ms_div     <= 6'd0;
            song_ms    <= 32'd0;
            load       <= 1'b0;
            inc0 <= 24'd0; inc1 <= 24'd0; inc2 <= 24'd0;
            vol0 <= 8'd0;  vol1 <= 8'd0;  vol2 <= 8'd0;
            phase0 <= 24'd0; phase1 <= 24'd0; phase2 <= 24'd0;
            env0 <= 8'd0; env1 <= 8'd0; env2 <= 8'd0;
            lfsr <= 16'hACE1;
        end
        else begin
            if (start_pulse) begin
                running  <= 1'b1;
                // Audio control write also carries the practice cue. Keep
                // the local millisecond counter at zero on every restart.
                step     <= wr_data[17:8];
                step_cnt <= wr_data[31:18];
                ms_div   <= 6'd0;
                song_ms  <= 32'd0;
                load     <= 1'b1;
                phase0 <= 24'd0; phase1 <= 24'd0; phase2 <= 24'd0;
                env0 <= 8'd0; env1 <= 8'd0; env2 <= 8'd0;
                lfsr <= 16'hACE1;
            end
            if (stop_pulse)
                running <= 1'b0;

            // pattern fetch: q* now corresponds to the new step one
            // cycle after step changes
            if (load) begin
                inc0 <= pat0[step][31:8];
                inc1 <= pat1[step][31:8];
                inc2 <= pat2[step][31:8];
                vol0 <= pat0[step][7:0];
                vol1 <= pat1[step][7:0];
                vol2 <= pat2[step][7:0];
                load <= 1'b0;
            end

            if (running && sample_tick && !start_pulse && !stop_pulse) begin
                // 1 kHz song clock
                if (ms_div == 6'd47) begin
                    ms_div  <= 6'd0;
                    song_ms <= song_ms + 32'd1;
                end
                else begin
                    ms_div <= ms_div + 6'd1;
                end

                // sequencer
                if (step_cnt == STEP_SAMPLES - 1) begin
                    step_cnt <= 14'd0;
                    if (step >= step_end) begin
                        step <= 10'd0;
                        load <= 1'b1;
                    end
                    else begin
                        step <= step + 10'd1;
                        load <= 1'b1;
                    end
                end
                else begin
                    step_cnt <= step_cnt + 14'd1;
                end

                // oscillators
                phase0 <= phase0 + inc0;
                phase1 <= phase1 + inc1;
                phase2 <= phase2 + inc2;

                // simple per-sample volume smoothing (attack/release)
                if (env0 < vol0)
                    env0 <= env0 + ((vol0 - env0) >> 4) + 8'd1;
                else if (env0 > vol0)
                    env0 <= env0 - ((env0 - vol0) >> 4) - 8'd1;

                if (env1 < vol1)
                    env1 <= env1 + ((vol1 - env1) >> 4) + 8'd1;
                else if (env1 > vol1)
                    env1 <= env1 - ((env1 - vol1) >> 4) - 8'd1;

                if (env2 < vol2)
                    env2 <= env2 + ((vol2 - env2) >> 4) + 8'd1;
                else if (env2 > vol2)
                    env2 <= env2 - ((env2 - vol2) >> 4) - 8'd1;

                lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
            end
        end
    end

    //-----------------------------------------------------------------
    // Waveforms and mix
    //-----------------------------------------------------------------
    wire signed [15:0] square = phase0[23] ? 16'sd12000 : -16'sd12000;

    reg signed [15:0] tri_lut [0:31];
    integer k;
    initial begin
        for (k = 0; k < 32; k = k + 1) begin
            if (k < 16) tri_lut[k] = $signed(k * 4096 - 32768);
            else        tri_lut[k] = $signed((31 - k) * 4096 - 32768);
        end
    end
    wire signed [15:0] triangle = tri_lut[phase1[23:19]];

    wire signed [15:0] noise = lfsr[15] ? 16'sd10000 : -16'sd10000;

    wire signed [31:0] mix0 = square   * $signed({1'b0, env0});
    wire signed [31:0] mix1 = triangle * $signed({1'b0, env1});
    wire signed [31:0] mix2 = noise    * $signed({1'b0, env2});
    wire signed [31:0] mix  = mix0 + mix1 + mix2;

    // Clock the 24 kHz SD stream from the same divider as the 1 ms chart.
    reg use_pcm;
    reg signed [15:0] current;
    assign pcm_on=use_pcm;
    assign pcm_pop=use_pcm && running && sample_tick && !ms_div[0] &&
                   !pcm_fault && !stop_pulse && !start_pulse;
    always @(posedge clk) begin
        if(rst || stop_pulse) begin use_pcm<=0; current<=0; end
        else if(start_pulse) begin use_pcm<=pcm_select && pcm_available && !pcm_fault; current<=0; end
        else if(pcm_fault || (pcm_pop && !pcm_available)) use_pcm<=0;
        else if(pcm_pop) current<=pcm_data;
    end
    // One 24 kHz sample per two mixer ticks, five independent playheads.
    // Round-robin reads take five 40 MHz clocks (125 ns) per pass.
    // Separate 16K and 4K banks avoid rounding the whole ROM up to 32K.
    // The DDR2 controller also needs physical block RAM for line buffers.
    // Use LUT ROM for the main bank in that build, keeping the same latency.
`ifdef USE_DDR
    (* rom_style="distributed" *)
`else
    (* rom_style="block" *)
`endif
    reg signed [7:0] cues[0:16383];
    (* rom_style="distributed" *) reg signed [7:0] tail[0:4095];
    initial begin
        $readmemh("cues_main.mem",cues);
        $readmemh("cues_tail.mem",tail);
    end
    wire [14:0] playhead[0:4];
    reg [2:0] scan,returned;
    wire [14:0] fetch_addr=playhead[scan];
    reg signed [7:0] front_data,tail_data;
    reg use_tail;
    wire signed [7:0] fetched=use_tail ? tail_data : front_data;
    always @(posedge clk) begin
        scan<=rst || scan==4 ? 0 : scan+1'b1;
        returned<=scan;
        front_data<=cues[fetch_addr[13:0]];
        tail_data<=tail[fetch_addr[11:0]];
        use_tail<=fetch_addr[14];
    end
    wire signed [18:0] voice[0:4];
    genvar l;
    generate for(l=0;l<5;l=l+1) begin: bell
        reg signed [7:0] sample;
        reg [14:0] env,addr;
        assign playhead[l]=addr;
        wire swipe=hits[l+10],catch_note=hits[l+5];
        always @(posedge clk) begin
            if(rst || !running || stop_pulse || start_pulse) begin
                env<=0; addr<=0; sample<=0;
            end else if(!paused && (hits[l] || catch_note || swipe)) begin
                addr<=swipe ? 14336 : catch_note ? 8192 : 0;
                env<=swipe || catch_note ? 12288 : 16384;
                sample<=0;
            end else begin
                if(sample_tick && env!=0) begin
                    env<=env-1'b1;
                    if(env[0] && env!=1) addr<=addr+1'b1;
                end
                if(returned==l) sample<=fetched;
            end
        end
        wire signed [18:0] wide={{11{sample[7]}},sample};
        assign voice[l]=env==0 ? 0 : (wide<<<4)+(wide<<<3)+(wide<<<1);
    end endgenerate
    reg signed [18:0] effects;
    // 0x0033001c decodes as channel 3, outside the three pattern banks.
    reg [2:0] backing_gain,hit_gain;
    always @(posedge clk) begin
        if(rst) begin backing_gain<=4; hit_gain<=4; end
        else if(wr_en && wr_ch==3) begin
            backing_gain<=wr_data[2:0]; hit_gain<=wr_data[6:4];
        end
    end
    function signed [31:0] attenuate(input signed [31:0] v,input [2:0] amount);
        case(amount)
            0:attenuate=0;
            1:attenuate=v>>>2;
            2:attenuate=v>>>1;
            3:attenuate=v-(v>>>2);
            default:attenuate=v;
        endcase
    endfunction
    reg signed [31:0] scaled;
    always @(posedge clk) begin
        effects<=voice[0]+voice[1]+voice[2]+voice[3]+voice[4];
        // Leave headroom for five keys. Synth pattern max gains are
        // 140/170/120. Five voices peak at 5 * 119 * 26 = 15470.
        scaled<=attenuate(use_pcm ? ($signed(current) >>> 1) : (mix >>> 9),backing_gain) +
                attenuate(effects,hit_gain);
    end

    reg signed [15:0] sat;
    always @(*) begin
        if (scaled > 32'sd32767)       sat = 16'sd32767;
        else if (scaled < -32'sd32768) sat = -16'sd32768;
        else                           sat = scaled[15:0];
    end

    wire signed [5:0] exit_gain = exit_fade>=16 ? 0 : 16-exit_fade;
    reg signed [13:0] level;
    always @(posedge clk) level <= $signed(sat[15:8]) * exit_gain;
    wire [7:0] pwm_val = level[11:4] ^ 8'h80;

    //-----------------------------------------------------------------
    // 8-bit PWM, 40 MHz / 256 = 156.25 kHz carrier
    //-----------------------------------------------------------------
    reg [7:0] pwm_cnt;
    always @(posedge clk) begin
        if (rst) begin
            pwm_cnt <= 8'd0;
            aud_pwm <= 1'b0;
        end
        else begin
            pwm_cnt <= pwm_cnt + 8'd1;
            aud_pwm <= (pwm_cnt < (running && !paused ? pwm_val : 8'd128));
        end
    end

endmodule

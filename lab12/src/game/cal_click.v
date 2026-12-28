// Terminal-only tap calibration clicks: 20 beats, 625 ms apart.
// t0 = ms+1000 on an accepted start; first 4 beats are lead-in.
module cal_click(
    input wire clk,
    input wire rst,
    input wire [31:0] ms,
    input wire start,
    input wire stop,
    input wire mode,
    input wire audio_run,
    input wire audio_paused,
    output reg [31:0] t0,
    output wire [31:0] state,
    output reg cal_tone_active,
    output reg cal_pwm
);
    reg running, done, reject;
    reg [4:0] beat;
    reg [7:0] sent;
    reg [31:0] ms_d, next_target;
    reg [15:0] phase;
    reg [20:0] tone_age;
    reg [7:0] pwm_cnt;
    reg [15:0] tri_wave;
    reg [7:0] pwm_level;
    wire [31:0] end_time;
    assign end_time = t0 + 32'd19 * 32'd625 + 32'd250;
    assign state = {16'd0, sent, 5'd0, reject, done, running};

    always @(posedge clk) begin
        if (rst) begin
            running <= 0; done <= 0; reject <= 0;
            beat <= 0; sent <= 0;
            t0 <= 0; ms_d <= 0; next_target <= 0;
            cal_tone_active <= 0; cal_pwm <= 0;
            phase <= 0; tone_age <= 0; pwm_cnt <= 0;
        end else begin
            ms_d <= ms;
            pwm_cnt <= pwm_cnt + 1'b1;
            if (stop || (running && (mode || audio_run || audio_paused))) begin
                running <= 0; done <= 0; reject <= 0;
                cal_tone_active <= 0;
            end else if (start) begin
                if (!mode && !audio_run && !audio_paused && !running) begin
                    t0 <= ms + 32'd1000;
                    next_target <= ms + 32'd1000;
                    beat <= 0; sent <= 0;
                    running <= 1; done <= 0; reject <= 0;
                end else begin
                    reject <= 1;
                end
            end else if (running) begin
                if (beat < 5'd20 && $signed(ms - next_target) >= 0) begin
                    beat <= beat + 1'b1;
                    sent <= sent + 8'd1;
                    next_target <= next_target + 32'd625;
                    cal_tone_active <= 1;
                    tone_age <= 0;
                    phase <= 0;
                end else if (beat >= 5'd20 && $signed(ms - end_time) >= 0) begin
                    running <= 0;
                    done <= 1;
                end
            end
            if (cal_tone_active) begin
                tone_age <= tone_age + 1'b1;
                phase <= (phase == 16'd49999) ? 16'd0 : phase + 1'b1;
                if (tone_age >= 21'd1400000) cal_tone_active <= 0;
            end
            tri_wave = (phase < 16'd25000) ? phase : (16'd50000 - phase);
            pwm_level = 8'd128 + (tri_wave >> 11) - 8'd6;
            cal_pwm <= (pwm_cnt < pwm_level);
        end
    end
endmodule

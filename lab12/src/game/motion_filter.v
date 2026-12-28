// ADXL362 sample conditioning: 64-sample zero calibration, low-pass filter,
// star-dust offsets and a robust two-of-five shock trigger.
module motion_filter(
    input  wire               clk,
    input  wire               rst,
    input  wire               enable,
    input  wire               valid,
    input  wire               timeout,
    input  wire               sample_valid,
    input  wire signed [15:0] sample_x,
    input  wire signed [15:0] sample_y,
    input  wire signed [15:0] sample_z,
    input  wire [31:0]        ms,
    output reg  signed [7:0]  offset_x,
    output reg  signed [7:0]  offset_y,
    output reg                trigger,
    output reg  [7:0]         trigger_count,
    output reg                calibrated,
    output reg                armed
);
    localparam signed [15:0] ZERO_RANGE = 16'sd80;
    localparam signed [15:0] SHOCK_HIGH = 16'sd350;
    localparam signed [15:0] SHOCK_LOW  = 16'sd100;
    localparam signed [15:0] DEADZONE  = 16'sd40;

    function signed [15:0] abs16(input signed [15:0] v);
        begin
            abs16 = (v < 0) ? -v : v;
        end
    endfunction

    function signed [7:0] clamp_off(input signed [15:0] v, input integer lim);
        begin
            if (v > lim) clamp_off = lim[7:0];
            else if (v < -lim) clamp_off = -lim[7:0];
            else clamp_off = v[7:0];
        end
    endfunction

    function [2:0] pop5(input [4:0] v);
        begin
            pop5 = {1'b0,v[0]} + {1'b0,v[1]} + {1'b0,v[2]} +
                   {1'b0,v[3]} + {1'b0,v[4]};
        end
    endfunction

    // Calibration accumulation
    reg [5:0]  cal_count;
    reg signed [21:0] sum_x, sum_y, sum_z;
    reg signed [15:0] min_x, max_x, min_y, max_y, min_z, max_z;
    reg signed [15:0] zero_x, zero_y, zero_z;

    // Running low-pass state and offsets
    reg signed [15:0] lp_x, lp_y, lp_z;
    reg signed [15:0] dx_c, dy_c;
    reg signed [15:0] dx_eff, dy_eff;
    reg signed [15:0] dx_scaled, dy_scaled;

    // Shock trigger state
    reg [4:0]  hist;
    reg [4:0]  quiet_count;
    reg [31:0] last_trigger_ms;
    reg [31:0] last_cal_ms;
    wire signed [15:0] shock_x = abs16(sample_x - lp_x);
    wire signed [15:0] shock_y = abs16(sample_y - lp_y);
    wire signed [15:0] shock_z = abs16(sample_z - lp_z);
    wire signed [15:0] shock_max = (shock_x > shock_y) ?
                                    ((shock_x > shock_z) ? shock_x : shock_z) :
                                    ((shock_y > shock_z) ? shock_y : shock_z);
    wire shock_now = (shock_max > SHOCK_HIGH);
    wire calm_now  = (shock_max < SHOCK_LOW);
    wire [4:0] hist_next = {hist[3:0], shock_now};
    wire [2:0] shock_recent = pop5(hist_next);

    wire signed [15:0] nx_min = (sample_x < min_x) ? sample_x : min_x;
    wire signed [15:0] nx_max = (sample_x > max_x) ? sample_x : max_x;
    wire signed [15:0] ny_min = (sample_y < min_y) ? sample_y : min_y;
    wire signed [15:0] ny_max = (sample_y > max_y) ? sample_y : max_y;
    wire signed [15:0] nz_min = (sample_z < min_z) ? sample_z : min_z;
    wire signed [15:0] nz_max = (sample_z > max_z) ? sample_z : max_z;
    wire unstable = ((nx_max - nx_min) > ZERO_RANGE) ||
                    ((ny_max - ny_min) > ZERO_RANGE) ||
                    ((nz_max - nz_min) > ZERO_RANGE);

    wire signed [15:0] xf = lp_x + ((sample_x - lp_x) >>> 3);
    wire signed [15:0] yf = lp_y + ((sample_y - lp_y) >>> 3);
    wire signed [15:0] zf = lp_z + ((sample_z - lp_z) >>> 3);

    always @(posedge clk) begin
        trigger <= 1'b0;
        if (rst) begin
            cal_count <= 0; sum_x <= 0; sum_y <= 0; sum_z <= 0;
            min_x <= 0; max_x <= 0; min_y <= 0; max_y <= 0; min_z <= 0; max_z <= 0;
            zero_x <= 0; zero_y <= 0; zero_z <= 0;
            lp_x <= 0; lp_y <= 0; lp_z <= 0;
            offset_x <= 0; offset_y <= 0;
            trigger_count <= 0; calibrated <= 0; armed <= 0;
            hist <= 0; quiet_count <= 0; last_trigger_ms <= 0; last_cal_ms <= 0;
        end
        else if (!enable || !valid || timeout) begin
            cal_count <= 0; sum_x <= 0; sum_y <= 0; sum_z <= 0;
            calibrated <= 0; armed <= 0; offset_x <= 0; offset_y <= 0;
            hist <= 0; quiet_count <= 0;
        end
        else if (sample_valid) begin
            if (!calibrated) begin
                // Restart the window on motion or on the first sample.
                if (cal_count == 0) begin
                    cal_count <= 1;
                    sum_x <= sample_x; sum_y <= sample_y; sum_z <= sample_z;
                    min_x <= sample_x; max_x <= sample_x;
                    min_y <= sample_y; max_y <= sample_y;
                    min_z <= sample_z; max_z <= sample_z;
                end
                else if (unstable) begin
                    cal_count <= 1;
                    sum_x <= sample_x; sum_y <= sample_y; sum_z <= sample_z;
                    min_x <= sample_x; max_x <= sample_x;
                    min_y <= sample_y; max_y <= sample_y;
                    min_z <= sample_z; max_z <= sample_z;
                end
                else begin
                    sum_x <= sum_x + sample_x;
                    sum_y <= sum_y + sample_y;
                    sum_z <= sum_z + sample_z;
                    min_x <= nx_min; max_x <= nx_max;
                    min_y <= ny_min; max_y <= ny_max;
                    min_z <= nz_min; max_z <= nz_max;
                    if (cal_count == 6'd63) begin
                        zero_x <= (sum_x + sample_x) >>> 6;
                        zero_y <= (sum_y + sample_y) >>> 6;
                        zero_z <= (sum_z + sample_z) >>> 6;
                        lp_x <= (sum_x + sample_x) >>> 6;
                        lp_y <= (sum_y + sample_y) >>> 6;
                        lp_z <= (sum_z + sample_z) >>> 6;
                        calibrated <= 1'b1;
                        armed <= 1'b1;
                        last_cal_ms <= ms;
                        last_trigger_ms <= ms;
                        hist <= 0;
                        quiet_count <= 0;
                    end
                    else cal_count <= cal_count + 6'd1;
                end
            end
            else begin
                lp_x <= xf; lp_y <= yf; lp_z <= zf;
                dx_c = xf - zero_x;
                dy_c = yf - zero_y;
                dx_eff = (dx_c > DEADZONE) ? (dx_c - DEADZONE) :
                         (dx_c < -DEADZONE) ? (dx_c + DEADZONE) : 16'sd0;
                dy_eff = (dy_c > DEADZONE) ? (dy_c - DEADZONE) :
                         (dy_c < -DEADZONE) ? (dy_c + DEADZONE) : 16'sd0;
                dx_scaled = (dx_eff * 10) >>> 8;
                dy_scaled = (dy_eff * 10) >>> 9;
                offset_x <= clamp_off(dx_scaled, 12);
                offset_y <= clamp_off(dy_scaled, 6);

                if (armed) begin
                    hist <= hist_next;
                    if (shock_recent >= 3'd2) begin
                        trigger <= 1'b1;
                        trigger_count <= (trigger_count == 8'hFF) ? 8'hFF :
                                         trigger_count + 8'd1;
                        armed <= 1'b0;
                        hist <= 0;
                        quiet_count <= 0;
                        last_trigger_ms <= ms;
                    end
                end
                else begin
                    if (calm_now) begin
                        if (quiet_count < 5'd31) quiet_count <= quiet_count + 5'd1;
                    end
                    else quiet_count <= 0;
                    if (quiet_count >= 5'd20 && (ms - last_trigger_ms) >= 32'd1500)
                        armed <= 1'b1;
                end
            end
        end
    end
endmodule

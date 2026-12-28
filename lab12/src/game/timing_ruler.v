// Turns real manual TAP/HOLD judgement errors into a short green LED ruler.
// delta is signed 10-bit milliseconds: negative = early (left), positive = late (right).
module timing_ruler(
    input wire clk,
    input wire rst,
    input wire strobe,
    input wire [9:0] delta,
    input wire enable,
    input wire start,
    input wire run,
    input wire paused,
    input wire [31:0] ms,
    output reg [15:0] lamps,
    output reg [3:0] level
);
    wire signed [10:0] sd = {delta[9], delta};
    wire [10:0] mag = sd[10] ? (~sd + 1'b1) : sd;
    wire [9:0] mag9 = mag[10] ? 10'd512 : mag[9:0];

    reg [31:0] ms_d;
    wire ms_tick = (ms != ms_d);
    reg active;
    reg [7:0] age;
    reg [4:0] merge;
    reg neg;
    reg [9:0] curmag;
    reg [3:0] step;
    reg [15:0] mask;
    reg [3:0] fade;
    integer shift;

    always @(posedge clk) begin
        ms_d <= ms;
        if (rst) begin
            active <= 0; age <= 0; merge <= 0;
            neg <= 0; curmag <= 0;
            ms_d <= 0;
        end else if (!enable || start || !run || paused) begin
            active <= 0; age <= 0; merge <= 0;
        end else begin
            if (ms_tick) begin
                if (merge != 0) merge <= merge - 1'b1;
                if (active) begin
                    if (age < 8'd200) age <= age + 1'b1;
                    else active <= 0;
                end
            end
            if (strobe) begin
                if (!active || merge == 0) begin
                    active <= 1;
                    age <= 0;
                    merge <= 5'd20;
                    neg <= sd[10];
                    curmag <= mag9;
                end else if (mag9 > curmag) begin
                    neg <= sd[10];
                    curmag <= mag9;
                end
            end
        end
    end

    always @(*) begin
        mask = 16'h0000;
        fade = 4'd0;
        step = 4'd0;
        shift = 0;
        if (active) begin
            if (curmag <= 15) begin
                mask = 16'h0180;
            end else begin
                if (curmag <= 35) step = 1;
                else if (curmag <= 55) step = 2;
                else if (curmag <= 75) step = 3;
                else if (curmag <= 95) step = 4;
                else if (curmag <= 115) step = 5;
                else if (curmag <= 135) step = 6;
                else step = 7;
                if (neg) begin
                    if (step >= 7) shift = 15;
                    else shift = 8 + step;
                end else begin
                    if (step >= 7) shift = 0;
                    else shift = 7 - step;
                end
                mask = 16'h0001 << shift;
            end
            if (age < 120) fade = 4'd15;
            else if (age < 200) fade = ((12'd200 - age) * 12'd3 + 12'd15) >> 4;
        end
        lamps = mask;
        level = fade;
    end
endmodule

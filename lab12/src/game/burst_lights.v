// Screen-firework event detector and 16-LED / RGB burst layer.
// Only committed PLAY frames can trigger; history is frozen/cleared on pause
// or page changes so the lights never replay an old burst.
module burst_lights(
    input  wire        clk,
    input  wire        rst,
    input  wire        commit,       // one-cycle pulse after stage_video commit
    input  wire [1:0]  page,
    input  wire [1:0]  quality,
    input  wire        enable,       // SW11
    input  wire        run,
    input  wire        paused,
    input  wire        start,
    input  wire [31:0] ms,
    input  wire [31:0] fw0,
    input  wire [31:0] fw1,
    input  wire [31:0] fw2,
    output reg  [15:0] lamps,
    output reg  [3:0]  level,
    output reg  [23:0] rgb,
    output reg  [7:0]  count
);
    wire [31:0] fw[0:2];
    assign fw[0] = fw0;
    assign fw[1] = fw1;
    assign fw[2] = fw2;

    reg        commit_d;
    reg [2:0]  prev_valid;
    reg [6:0]  prev_age[0:2];
    reg [2:0]  active;
    reg [31:0] start_ms[0:2];
    reg [2:0]  big;
    reg [1:0]  hue[0:2];
    reg         resume_frame;

    integer g;
    integer inc;
    always @(posedge clk) begin
        commit_d <= commit;
        if (rst) begin
            commit_d   <= 1'b0;
            prev_valid <= 3'b000;
            active     <= 3'b000;
            count      <= 8'd0;
            big        <= 3'b000;
            resume_frame <= 0;
            for (g = 0; g < 3; g = g + 1) begin
                prev_age[g] <= 7'd0;
                start_ms[g] <= 32'd0;
            end
        end
        else begin
            if (!run || start || !enable || quality == 2'd0 ||
                page != 2'd1) begin
                prev_valid <= 3'b000;
                resume_frame <= 0;
                active     <= 3'b000;
                for (g = 0; g < 3; g = g + 1)
                    prev_age[g] <= 7'd0;
            end
            else if (paused) begin
                active <= 0;
                resume_frame <= 1;
            end else begin
                if (commit_d) begin
                    resume_frame <= 0;
                    inc = 0;
                    for (g = 0; g < 3; g = g + 1) begin
                        if (fw[g][31] &&
                            (!prev_valid[g] || fw[g][6:0] < prev_age[g])) begin
                            if (!resume_frame && (!fw[g][18] || quality == 2) && fw[g][6:0] <= 7'd4) begin
                                active[g]   <= 1'b1;
                                start_ms[g] <= ms;
                                big[g]      <= fw[g][18];
                                hue[g]      <= fw[g][17:16];
                                inc = inc + 1;
                            end
                        end
                        prev_valid[g] <= fw[g][31];
                        prev_age[g]   <= fw[g][6:0];
                    end
                    count <= count + inc[7:0];
                end
                for (g = 0; g < 3; g = g + 1) begin
                    if (active[g] &&
                        (ms - start_ms[g]) >= (big[g] ? 32'd300 : 32'd200))
                        active[g] <= 1'b0;
                end
                if (!enable || quality == 2'd0)
                    active <= 3'b000;
            end
        end
    end

    function [3:0] step_of(input [31:0] e);
        begin
            if      (e < 32'd25)  step_of = 4'd0;
            else if (e < 32'd50)  step_of = 4'd1;
            else if (e < 32'd75)  step_of = 4'd2;
            else if (e < 32'd100) step_of = 4'd3;
            else if (e < 32'd125) step_of = 4'd4;
            else if (e < 32'd150) step_of = 4'd5;
            else if (e < 32'd175) step_of = 4'd6;
            else if (e < 32'd200) step_of = 4'd7;
            else if (e < 32'd225) step_of = 4'd8;
            else if (e < 32'd250) step_of = 4'd9;
            else if (e < 32'd275) step_of = 4'd10;
            else                  step_of = 4'd11;
        end
    endfunction

    function [15:0] grow(input [15:0] base, input [3:0] s);
        reg [15:0] m;
        integer k;
        begin
            m = base;
            for (k = 1; k <= 11; k = k + 1)
                if (s >= k[3:0]) m = m | (base << k) | (base >> k);
            grow = m;
        end
    endfunction

    function [11:0] palette(input [1:0] c);
        palette = c==0 ? 12'hfc6 : c==1 ? 12'h6df : 12'hf8b;
    endfunction
    reg [15:0] burst;
    reg [31:0] age;
    integer j;
    always @* begin
        burst  = 16'd0;
        level  = 4'd0;
        rgb    = 24'd0;
        for (j = 0; j < 3; j = j + 1) begin
            age = ms - start_ms[j];
            if (active[j] && age < (big[j] ? 32'd300 : 32'd200)) begin
                if (j == 0)
                    burst = burst | grow(16'h1000, step_of(age));
                else if (j == 1)
                    burst = burst | grow(16'h0180, step_of(age));
                else
                    burst = burst | grow(16'h0008, step_of(age));
                if (4'd15 - step_of(age) > level) level = 4'd15 - step_of(age);
            end
        end
        // LD17 (left), LD16 (right). Centre shells illuminate both.
        rgb[23:12] = active[0] ? palette(hue[0]) : active[1] ? palette(hue[1]) : 0;
        rgb[11:0]  = active[2] ? palette(hue[2]) : active[1] ? palette(hue[1]) : 0;
        lamps = burst;
    end
endmodule

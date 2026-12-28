`timescale 1ns / 1ps
module clk_gen(
    input  wire clk_in,
    output wire clk200, clk40,
    output wire locked
);
    wire clkfb;
    wire clk200_raw, clk40_raw;
    MMCME2_BASE #(
        .BANDWIDTH("OPTIMIZED"),
        .CLKIN1_PERIOD(10.0),
        .CLKFBOUT_MULT_F(10.0),
        .DIVCLK_DIVIDE(1),
        .CLKOUT0_DIVIDE_F(5.0),
        .CLKOUT1_DIVIDE(25),
        .CLKOUT0_DUTY_CYCLE(0.5),
        .STARTUP_WAIT("FALSE")
    ) u_mmcm (
        .CLKIN1(clk_in),
        .CLKFBIN(clkfb),
        .CLKFBOUT(clkfb),
        .CLKOUT0(clk200_raw), .CLKOUT1(clk40_raw),
        .PWRDWN(1'b0),.RST(1'b0),
        .LOCKED(locked)
    );
    BUFG u_bufg (.I(clk200_raw), .O(clk200));
    BUFG u_pixel (.I(clk40_raw), .O(clk40));
endmodule

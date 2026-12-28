`timescale 1ns/1ps
// One global pixel domain. Only the selected clock reaches logic.
module clk_gen(input clk_in,hd,output pixel,locked);
 wire refclk,i100;
 IBUF pad(.I(clk_in),.O(i100));
 BUFG g100(.I(i100),.O(refclk));
 wire hc,hf,hl;
 MMCME2_BASE #(.CLKIN1_PERIOD(10.0),.CLKFBOUT_MULT_F(37.125),
   .DIVCLK_DIVIDE(5),.CLKOUT0_DIVIDE_F(10.0)) hd_pll(
   .CLKIN1(refclk),.CLKFBIN(hf),.CLKFBOUT(hf),.CLKOUT0(hc),
   .RST(1'b0),.PWRDWN(1'b0),.LOCKED(hl));
 BUFG hclk(.I(hc),.O(pixel));
 assign locked=hl;
endmodule

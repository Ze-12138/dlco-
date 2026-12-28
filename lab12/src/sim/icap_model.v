// Compile as SystemVerilog (Vivado File Type: SystemVerilog, or iverilog -g2012).
// Pin-level protocol checker. No reconfiguration is performed in simulation.
`timescale 1ns/1ps
module ICAPE2 #(parameter ICAP_WIDTH="", parameter [31:0] DEVICE_ID=0)
 (input CLK,CSIB,RDWRB,input [31:0] I,output [31:0] O);
 assign O=0;
 integer n=0;
 reg [31:0] target=32'hffffffff;
 reg [31:0] expected;
 initial if(ICAP_WIDTH!="X32"||DEVICE_ID!==32'h03631093)$fatal(1,"wrong ICAP parameters");
 always @(posedge CLK) begin
   if(CSIB===0)begin
     // Literal bit-swapped pin values, independent of the DUT's encoder.
     case(n)
      0:expected=32'hffffffff;
      1:expected=32'h5599aa66;
      2,7:expected=32'h04000000;
      3:expected=32'h0c400080;
      4:begin
        case(I)
        32'h00020000:target=32'h00400000;
        32'h00010000:target=32'h00800000;
        32'h00000000:target=0;
        default:$fatal(1,"bad WBSTAR pins %h",I);
        endcase
        expected=I;
      end
      5:expected=32'h0c000180;
      6:expected=32'h000000f0;
      default:$fatal(1,"repeated IPROG");
     endcase
     if(RDWRB!==0||I!==expected)$fatal(1,"bad ICAP edge %d %h expected %h",n,I,expected);
     n=n+1;
   end else if(n>0&&n<8)$fatal(1,"interrupted stream");
 end
endmodule


`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/09/06 19:51:55
// Design Name: 
// Module Name: exp1
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module alu_s(
    input      [3:0] A,
    input      [3:0] B,
    input      [2:0] ALUctr,
    output reg [3:0] F,
    output reg cf,
    output reg zero,
    output reg of
);
wire [3:0] BB;
wire [4:0] temp;
assign BB   = ~B;
assign temp = A + BB + 1'b1;

always @(*) begin
    cf   = 1'b0;
    zero = 1'b0;
    of   = 1'b0;
    case(ALUctr)
        3'b000: begin
            {cf, F} = A + B;
            of = (A[3]==B[3]) && (A[3]!=F[3]);
        end
        3'b001: begin
            cf = temp[4] ^ 1'b1;
            F  = temp[3:0];
            of = (A[3]==BB[3]) && (A[3]!=F[3]);
        end
        3'b010: F = ~A;
        3'b011: F = A & B;
        3'b100: F = A | B;
        3'b101: F = A ^ B;
        3'b110: F = $signed(A) < $signed(B) ? 4'b0001 : 4'b0000;
        3'b111: F = (A == B) ? 4'b0001 : 4'b0000;
    endcase
    zero = ~(| F);
end
endmodule

module seg7_dec(
    input      [3:0] b,
    output reg [6:0] h
);
always @(*) begin
    case(b)
        4'b0000: h = 7'b1000000;
        4'b0001: h = 7'b1111001;
        4'b0010: h = 7'b0100100;
        4'b0011: h = 7'b0110000;
        4'b0100: h = 7'b0011001;
        4'b0101: h = 7'b0010010;
        4'b0110: h = 7'b0000010;
        4'b0111: h = 7'b1111000;
        4'b1000: h = 7'b0000000;
        4'b1001: h = 7'b0011000;
        4'b1010: h = 7'b0001000;
        4'b1011: h = 7'b0000011;
        4'b1100: h = 7'b1000110;
        4'b1101: h = 7'b0100001;
        4'b1110: h = 7'b0000100;
        4'b1111: h = 7'b0001110;
        default: h = 7'b1111111;
    endcase
end
endmodule

module alu_top(
    input      [3:0] A,
    input      [3:0] B,
    input      [2:0] ALUctr,
    output [6:0] seg,
    output [7:0] AN,
    output led_cf,
    output led_zero,
    output led_of
);
wire [3:0] F;
wire cf, zero, of;

alu_s u_alu(.A(A),.B(B),.ALUctr(ALUctr),.F(F),.cf(cf),.zero(zero),.of(of));
seg7_dec u_dec(.b(F),.h(seg));

assign AN = 8'b11111110;
assign led_cf   = cf;
assign led_zero = zero;
assign led_of   = of;

endmodule

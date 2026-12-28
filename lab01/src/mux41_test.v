`timescale 10 ns/1 ns
module mux41_test();
reg [3:0] a;
reg [1:0] s;
wire y;

mux41 u1(
    .a(a),
    .s(s),
    .y(y)
);

initial begin
s=2'b00;a=4'b1110;#10;
a=4'b0001;#10;
s=2'b01;a=4'b1110;#10;
a=4'b0010;#10;
s=2'b10;a=4'b1010;#10;
a=4'b0100;#10;
s=2'b11;a=4'b1111;#10;
a=4'b1001;#10;
end
endmodule
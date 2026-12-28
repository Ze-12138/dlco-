module exp2(
	input  [7:0] SW,
	input  en,
	output reg valid,
	output [7:0] An,
	output [6:0] F
	);

    //add your code here
    assign An=8'b11111110;
    reg [3:0]code;
    wire [6:0]seg_out;
    always@(*) begin
    if(en) begin
    casez(SW)
    8'b1???????:code=4'b0111;
    8'b01??????:code=4'b0110;
    8'b001?????:code=4'b0101;
    8'b0001????:code=4'b0100;
    8'b00001???:code=4'b0011;
    8'b000001??:code=4'b0010;
    8'b0000001?:code=4'b0001;
    8'b00000000:code=4'b0000;
    default:code=4'b0000;
    endcase
    valid=(SW!=8'd0);
    end
    else begin
    code=4'b0000;
    valid=1'b0;
    end
    end
bcd7seg u_seg(.b(code),.h(seg_out));
assign F=valid?seg_out:7'b1111111;
endmodule


module bcd7seg(
	 input  [3:0] b,
	 output reg [6:0] h
	 );

   //add your code here
   always@(*) begin
   case(b)
    4'b0000: h = 7'b1000000;
    4'b0001: h = 7'b1111001;
    4'b0010: h = 7'b0100100;
    4'b0011: h = 7'b0110000;
    4'b0100: h = 7'b0011001;
    4'b0101: h = 7'b0010010;
    4'b0110: h = 7'b0000010;
    4'b0111: h = 7'b1111000;
    default:h = 7'b1111111;
    endcase
    end

	 
endmodule
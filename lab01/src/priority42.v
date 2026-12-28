module priority42(x,en,y,valid);
input [3:0] x;
input en;
output reg [1:0]y;
output reg valid;
integer i;
always @(x or en) begin
if (en) begin
casez(x)
4'b1???: begin y = 2'd3; valid = 1'b1; end
4'b01??: begin y = 2'd2; valid = 1'b1; end
4'b001?: begin y = 2'd1; valid = 1'b1; end
4'b0001: begin y = 2'd0; valid = 1'b1; end
default: begin y = 2'd0; valid = 1'b0; end
endcase
end
else
begin
y = 2'd0; valid = 1'b0;
end
end
endmodule
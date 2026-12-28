// RV32M execution unit. The caller holds valid until ready, then retires
// once. Older MEM/WB instructions drain while EX is occupied.
module rv32_muldiv(
    input wire clk,reset,valid,freeze,
    input wire [2:0] op,
    input wire [31:0] a,b,
    output wire ready,
    output reg [31:0] result
);
    localparam IDLE=0, MUL=1, SELECT_HALF=2, DIV=3, SIGN=4, DONE=5;
    reg [2:0] state;
    assign ready=state==DONE;
    // Signed 33-bit inputs cover both signed and unsigned 32-bit operands.
    reg signed [32:0] x,y;
    (* use_dsp = "yes" *) reg signed [65:0] product;
    reg high, rem_op, neg_q, neg_r;
    reg [31:0] quotient, remainder, divisor;
    reg [4:0] count;
    wire [32:0] trial={remainder,quotient[31]};
    wire [32:0] diff=trial-{1'b0,divisor};
    wire negative_a=!op[0] && a[31];
    wire negative_b=!op[0] && b[31];
    always @(posedge clk) begin
        if(reset) state<=IDLE;
        else if(!freeze) case(state)
            IDLE: if(valid) begin
                if(!op[2]) begin
                    x<={((op==1 || op==2) && a[31]),a};
                    y<={((op==1) && b[31]),b};
                    high<=op!=0;
                    state<=MUL;
                end else if(b==0) begin
                    result<=op[1] ? a : 32'hffffffff;
                    state<=DONE;
                end else begin
                    // Magnitudes also handle INT_MIN / -1 without a trap.
                    quotient<=negative_a ? -a : a;
                    divisor<=negative_b ? -b : b;
                    remainder<=0;
                    neg_q<=negative_a ^ negative_b;
                    neg_r<=negative_a;
                    rem_op<=op[1];
                    count<=31;
                    state<=DIV;
                end
            end
            MUL: begin product<=x*y; state<=SELECT_HALF; end
            SELECT_HALF: begin
                result<=high ? product[63:32] : product[31:0];
                state<=DONE;
            end
            DIV: begin
                // Invariant: remainder < divisor. A shift adds one dividend bit.
                remainder<=diff[32] ? trial[31:0] : diff[31:0];
                quotient<={quotient[30:0],!diff[32]};
                count<=count-1'b1;
                if(count==0) state<=SIGN;
            end
            SIGN: begin
                result<=rem_op ? (neg_r ? -remainder : remainder)
                               : (neg_q ? -quotient : quotient);
                state<=DONE;
            end
            default: state<=IDLE;
        endcase
    end
endmodule

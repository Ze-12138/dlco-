`timescale 1ns/1ps
module tb_muldiv;
    reg clk=0,reset=1,valid=0,freeze=0;
    always #5 clk=~clk;
    reg [2:0] op;
    reg [31:0] a,b,expected;
    wire [31:0] result;
    wire ready;
    rv32_muldiv dut(clk,reset,valid,freeze,op,a,b,ready,result);
    integer n=0,i,elapsed,seed=251240022;
    reg signed [63:0] lhs,rhs,prod;
    function automatic [31:0] edge_value(input integer k);
      case(k)
        0:edge_value=0; 1:edge_value=1; 2:edge_value=-1;
        3:edge_value=32'h80000000; 4:edge_value=32'h7fffffff;
        5:edge_value=32'h80000001; 6:edge_value=17; default:edge_value=-11;
      endcase
    endfunction
    initial begin
        repeat(2) @(negedge clk);
        reset=0; valid=1; op=4; a=43; b=7;
        repeat(10) @(negedge clk);
        reset=1; valid=0; @(negedge clk); reset=0;
        if(ready!==0) $fatal(1,"reset during division");
        for(i=0;i<4896;i=i+1)begin
            op=i/612;
            if(i%612<64)begin a=edge_value((i%612)/8); b=edge_value(i%8);end
            else begin a=$random(seed);b=$random(seed);end
            lhs=$signed(a);rhs=$signed(b);
            if(op==3 || op==5 || op==7)lhs={32'd0,a};
            if(op==2 || op==3 || op==5 || op==7)rhs={32'd0,b};
            prod=lhs*rhs;
            case(op)
              0:expected=prod[31:0];
              1,2,3:expected=prod[63:32];
              4,5:if(b==0)expected=32'hffffffff;else expected=lhs/rhs;
              6,7:if(b==0)expected=a;else expected=lhs%rhs;
            endcase
            valid=1; elapsed=0;
            while(ready!==1) begin
                freeze=(n%11==0 && elapsed==1);
                @(negedge clk);
                elapsed=elapsed+1;
                if(elapsed>36) $fatal(1,"timeout");
            end
            if(result!==expected) $fatal(1,"op %d, %h %h: %h != %h",op,a,b,result,expected);
            if(n%31==0) begin
                freeze=1; @(negedge clk);
                if(!ready || result!==expected) $fatal(1,"stall lost data");
            end
            freeze=0; @(negedge clk);
            if(ready!==0) $fatal(1,"duplicate");
            n=n+1;
        end
        if(n!=4896) $fatal(1,"missing vectors");
        $display("MULDIV PASS %0d cases, reset, freeze and back-to-back requests",n);
        $finish;
    end
endmodule

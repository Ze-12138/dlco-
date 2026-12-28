`timescale 1ns/1ps
// Exhaust all 256 phases with primary corner masks, flat fields and
// independent random RGB444 channels, submitting one sample every cycle.
module tb_note_aa;
    reg clk=0;
    always #12.5 clk=~clk;
    reg [3:0] u,v;
    reg [11:0] a,b,c,d,expect0,expect1,expect2,reference;
    wire [11:0] out;
    note_aa dut(clk,u,v,a,b,c,d,out);
    integer i,j,total=0,seed=731;
    initial begin
        for(i=0;i<4098;i=i+1) begin
            @(negedge clk);
            u=i&15;
            v=(i>>4)&15;
            case(i>>8)
                0: begin a='hfff; b=0; c=0; d=0; end
                1: begin a=0; b='hfff; c=0; d=0; end
                2: begin a=0; b=0; c='hfff; d=0; end
                3: begin a=0; b=0; c=0; d='hfff; end
                4: begin a='hfff; b=a; c=a; d=a; end
                5: begin a='h16e; b=a; c=a; d=a; end
                default: begin a=$random(seed); b=$random(seed); c=$random(seed); d=$random(seed); end
            endcase
            for(j=0;j<3;j=j+1)
                reference[4*j+:4]=(a[4*j+:4]*(16-u)*(16-v) + b[4*j+:4]*u*(16-v)
                                  +c[4*j+:4]*(16-u)*v + d[4*j+:4]*u*v + 128)/256;
            expect2=expect1; expect1=expect0; expect0=reference;
            @(posedge clk); #1;
            if(i>=2) begin
                if(out!==expect2) $fatal(1,"phase %d expected %h got %h",i-2,expect2,out);
                total=total+1;
            end
        end
        $display("FILTER PASS %d samples",total);
        $finish;
    end
endmodule

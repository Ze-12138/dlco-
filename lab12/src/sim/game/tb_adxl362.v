`timescale 1ns/1ps
module tb_adxl362;
    reg clk=0, rst=1, enable=1;
    reg [31:0] ms=0;
    integer msdiv=0;
    always #12.5 clk=~clk; // 40 MHz
    always @(posedge clk) begin
        if (msdiv == 39) begin msdiv<=0; ms<=ms+1; end
        else msdiv<=msdiv+1;
    end
    wire mosi, sclk, csn, miso;
    wire valid, timeout, sample_valid;
    wire signed [15:0] sx, sy, sz;

    reg [7:0] mem[0:63];
    reg [7:0] filter_ctl, power_ctl, status_reg;
    reg [7:0] rx_bytes[0:15];
    reg [7:0] rx_shift, resp_byte;
    integer rx_bit, rx_n, rbit, ridx, txn=0, i;
    reg miso_r=1'b0;
    reg unplugged=0;
    assign miso=unplugged ? 1'b1 : miso_r;

    adxl362_spi dut(.clk(clk),.rst(rst),.enable(enable),.ms(ms),
        .miso(miso),.mosi(mosi),.sclk(sclk),.csn(csn),
        .valid(valid),.timeout(timeout),.sample_valid(sample_valid),
        .sample_x(sx),.sample_y(sy),.sample_z(sz));

    function [7:0] resp_for(input integer n);
        begin
            resp_for = 8'h00;
            if (n >= 2 && rx_bytes[0] == 8'h0B) begin
                case (rx_bytes[1])
                    8'h00: begin
                        if (n == 2) resp_for = 8'hAD;
                        else if (n == 3) resp_for = 8'h1D;
                        else if (n == 4) resp_for = 8'hF2;
                    end
                    8'h0B: if (n == 2) resp_for = status_reg;
                    8'h0E: if (n <= 7) resp_for = mem[8'h0E + (n - 2)];
                    default: resp_for = 8'h00;
                endcase
            end
        end
    endfunction

    always @(negedge csn) begin
        rx_bit=0; rx_n=0; rx_shift=0;
        rbit=0; ridx=0; resp_byte=8'h00; miso_r=1'b0;
        for (i=0;i<16;i=i+1) rx_bytes[i]=8'h00;
    end
    always @(posedge sclk) if (!csn) begin
        rx_shift = {rx_shift[6:0], mosi};
        if (rx_bit == 7) begin
            rx_bytes[rx_n] = rx_shift;
            rx_n = rx_n + 1;
            rx_bit = 0;
        end
        else rx_bit = rx_bit + 1;
    end
    always @(negedge sclk) if (!csn) begin
        if (rbit == 7) begin
            rbit = 0;
            ridx = ridx + 1;
            resp_byte = resp_for(ridx);
            miso_r = resp_byte[7];
        end
        else begin
            rbit = rbit + 1;
            miso_r = resp_byte[7 - rbit];
        end
    end
    always @(posedge csn) if (!rst) begin
        if (rx_n >= 2 && rx_bytes[0] == 8'h0A && rx_n >= 3) begin
            if (rx_bytes[1] == 8'h2C) filter_ctl = rx_bytes[2];
            if (rx_bytes[1] == 8'h2D) power_ctl = rx_bytes[2];
        end
        if (power_ctl == 8'h02 && filter_ctl == 8'h13) status_reg = 8'h01;
        else status_reg = 8'h00;
        txn = txn + 1;
    end

    initial begin
        for (i=0;i<64;i=i+1) mem[i]=8'h00;
        filter_ctl=8'h00; power_ctl=8'h00; status_reg=8'h00;
        mem[8'h00]=8'hAD; mem[8'h01]=8'h1D; mem[8'h02]=8'hF2;
        mem[8'h0E]=8'h11; mem[8'h0F]=8'h02;
        mem[8'h10]=8'h22; mem[8'h11]=8'h03;
        mem[8'h12]=8'h33; mem[8'h13]=8'h04;
        repeat(5) @(negedge clk); rst=0;
        wait(valid===1'b1);
        wait(sample_valid===1'b1);
        @(negedge clk);
        if (sx !== 16'sd529 || sy !== 16'sd802 || sz !== 16'sd1075)
            $fatal(1,"ADXL sample mismatch %0d %0d %0d",sx,sy,sz);
        if (filter_ctl !== 8'h13 || power_ctl !== 8'h02)
            $fatal(1,"ADXL config mismatch filter=%02x power=%02x",filter_ctl,power_ctl);
        mem[14]=8'he8; mem[15]=8'h03;
        mem[16]=8'h18; mem[17]=8'hfc;
        @(negedge sample_valid); @(posedge sample_valid); @(negedge clk);
        if(sx!==16'sd1000 || sy!==-16'sd1000) $fatal(1,"signed acceleration");
        unplugged=1; wait(timeout); @(negedge clk);
        if(valid) $fatal(1,"fault not reported");
        unplugged=0; @(posedge sample_valid); @(negedge clk);
        if(!valid || timeout || sy!==-16'sd1000) $fatal(1,"recovery");
        wait(!csn && sclk); enable=0; repeat(3) @(negedge clk);
        if(!csn || sclk || valid) $fatal(1,"shutdown mid-transaction");
        $display("ADXL362 PASS signed, disconnect, retry, disable txn=%0d",txn);
        $finish;
    end
    initial begin
        #3000000;
        $display("ADXL_DBG t=%0t ms=%0d mstate=%0d op_active=%0d op_req=%0d done=%0d start=%0d busy=%0d seq=%0d csn=%0d sclk=%0d valid=%0d timeout=%0d txn=%0d filter=%02x power=%02x status=%02x",
            $time,ms,dut.mstate,dut.op_active,dut.op_req,dut.done,dut.start,dut.busy,dut.seq,csn,sclk,valid,timeout,txn,filter_ctl,power_ctl,status_reg);
        $fatal(1,"sensor simulation timeout");
    end
endmodule

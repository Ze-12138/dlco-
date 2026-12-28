// Compile as SystemVerilog (Vivado File Type: SystemVerilog, or iverilog -g2012).
module pages;
 reg clk=0; always #2 clk=!clk;
 reg [10:0] x=0;reg [9:0] y=0;
 reg [2:0] page=0;
 wire [11:0] rgb;
 display ui(clk,x,y,page,3'd3,16'd50,24'h000142,64'd0,4'd0,3'd0,1'b0,1'b0,3'b0,1'b0,1'b0,1'b0,16'd0,16'd0,8'd0,rgb);
 integer f,i;
 task automatic capture(input [2:0] p,input [511:0] file);
 begin
   page=p;repeat(20)@(negedge clk);
   f=$fopen(file,"wb");
   for(i=0;i<230410;i=i+1)begin
      x=(i%640)*2;y=(i/640)*2;
      @(negedge clk);
      if(i>=10)begin
        if(^rgb===1'bx)$fatal(1,"unknown at %d",i);
        $fwrite(f,"%c%c",{4'd0,rgb[11:8]},rgb[7:0]);
      end
   end
   $fclose(f);
 end endtask
 initial begin
   capture(0,"../../build/checks/home.bin");
   capture(4,"../../build/checks/music.bin");
   capture(5,"../../build/checks/video.bin");
   $display("PASS 3 VGA pages");$finish;
 end
endmodule

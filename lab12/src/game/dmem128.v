`timescale 1ns / 1ps

module dmem128 #(
    parameter integer WORDS = 32768,
    parameter INIT_FILE = "main_d.hex"
)(
    input  wire [31:0] addr,        
    output reg  [31:0] dataout,     
    input  wire [31:0] datain,      
    input  wire        rdclk,       
    input  wire        wrclk,       
    input  wire [2:0]  memop,       
    input  wire        we           
);

    localparam integer AW = $clog2(WORDS);


    (* ram_style = "block" *) reg [31:0] ram [0:WORDS-1];

    integer i;
    initial begin
        for (i = 0; i < WORDS; i = i + 1)
            ram[i] = 32'd0;
        $readmemh(INIT_FILE, ram);
    end

    wire [31:0] memin = (memop[1:0] == 2'b00) ? {4{datain[7:0]}}  :
                        (memop[1:0] == 2'b10) ? datain            :
                                                {2{datain[15:0]}};

    wire [3:0] be = (memop == 3'b010) ? 4'b1111 :                    
                    (memop == 3'b001) ? (addr[1] ? 4'b1100 : 4'b0011) :
                    (addr[1:0] == 2'd0) ? 4'b0001 :                  
                    (addr[1:0] == 2'd1) ? 4'b0010 :                  
                    (addr[1:0] == 2'd2) ? 4'b0100 :                  
                                          4'b1000;                   

    always @(posedge wrclk) begin
        if (we) begin
            if (be[0]) ram[addr[AW+1:2]][7:0]   <= memin[7:0];
            if (be[1]) ram[addr[AW+1:2]][15:8]  <= memin[15:8];
            if (be[2]) ram[addr[AW+1:2]][23:16] <= memin[23:16];
            if (be[3]) ram[addr[AW+1:2]][31:24] <= memin[31:24];
        end
    end

    reg [31:0] word_r;
    always @(posedge rdclk) begin
        word_r <= ram[addr[AW+1:2]];
    end

    wire [7:0]  byte_sel = word_r[{addr[1:0], 3'b000} +: 8];
    wire [15:0] half_sel = addr[1] ? word_r[31:16] : word_r[15:0];

    always @(*) begin
        case (memop)
            3'b000:  dataout = {{24{byte_sel[7]}},  byte_sel};   
            3'b001:  dataout = {{16{half_sel[15]}}, half_sel};   
            3'b100:  dataout = {24'b0, byte_sel};                
            3'b101:  dataout = {16'b0, half_sel};                
            default: dataout = word_r;                           
        endcase
    end

endmodule

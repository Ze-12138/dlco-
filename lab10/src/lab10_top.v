`timescale 1ns / 1ps
//=====================================================================
//  lab10_top : Nexys A7-100T board top for the RV32I pipeline CPU
//
//  * clock generation: free-run (100 kHz) or single-step via BTNC
//  * MMIO: SW[15:0] readable at 0xF000_0000
//          result register    0xF000_0004 (shown on the 7-seg display)
//          done flag          0xF000_0008 (decimal point of An[3])
//  * LED[15:0] = PC[15:0]
//
//  The demo program (sw/demo.hex) is the same one used in lab9:
//    SW[7:0]  = n
//    SW[9:8]  = function: 00 sum, 01 fib, 10 leap year, 11 prime
//    SW[10]   = 1 single-step mode
//=====================================================================
module lab10_top #(
    parameter integer HALF_RUN  = 500,      // free-run half period (100MHz cycles)
    parameter integer HALF_STEP = 50_000,   // single-step half period (1 ms)
    parameter integer DEBOUNCE  = 100_000,  // button debounce 1 ms
    parameter         PROGRAM   = "sw/demo.hex"
)(
    input  wire        clk_100m,    // E3   100 MHz
    input  wire        cpu_resetn,  // C12  red reset button, active low
    input  wire        btnc,        // N17  single-step button
    input  wire [15:0] SW,          // 16 switches
    output wire [15:0] LED,         // 16 LEDs
    output wire [7:0]  An,          // 7-seg digit select, active low
    output wire [7:0]  F            // 7-seg segments, active low
);

    wire cpu_rst = ~cpu_resetn;

    //=================================================================
    //  Switches
    //=================================================================
    wire [1:0] mode      = SW[9:8];
    wire       step_mode = SW[10];

    //=================================================================
    //  BTNC debounce: two-stage sync + 1 ms stable counter
    //=================================================================
    reg [1:0]  btn_sync;
    reg        btn_level;
    reg        btn_level_d;
    reg [16:0] db_cnt;

    always @(posedge clk_100m or posedge cpu_rst) begin
        if (cpu_rst) begin
            btn_sync    <= 2'b00;
            btn_level   <= 1'b0;
            btn_level_d <= 1'b0;
            db_cnt      <= 17'd0;
        end
        else begin
            btn_sync <= {btn_sync[0], btnc};

            if (btn_sync[1] == btn_level) begin
                db_cnt <= 17'd0;
            end
            else if (db_cnt == DEBOUNCE - 1) begin
                btn_level <= btn_sync[1];
                db_cnt    <= 17'd0;
            end
            else begin
                db_cnt <= db_cnt + 1'b1;
            end

            btn_level_d <= btn_level;
        end
    end

    wire btn_press = btn_level & ~btn_level_d;

    //=================================================================
    //  CPU clock: free-run divider or single-step FSM
    //=================================================================
    (* keep = "true" *) reg cpu_clk_reg;
    wire       cpu_clk;
    reg [1:0]  step_state;
    reg [31:0] half_cnt;

    always @(posedge clk_100m or posedge cpu_rst) begin
        if (cpu_rst) begin
            cpu_clk_reg <= 1'b1;
            step_state  <= 2'd0;
            half_cnt    <= 32'd0;
        end
        else if (step_mode) begin
            case (step_state)
                2'd0: begin
                    cpu_clk_reg <= 1'b1;
                    half_cnt <= 32'd0;
                    if (btn_press) begin
                        cpu_clk_reg <= 1'b0;   // falling edge: dmem read
                        step_state  <= 2'd1;
                    end
                end
                2'd1: begin
                    if (half_cnt == HALF_STEP - 1) begin
                        cpu_clk_reg <= 1'b1;   // rising edge: state update
                        half_cnt   <= 32'd0;
                        step_state <= 2'd2;
                    end
                    else begin
                        half_cnt <= half_cnt + 1'b1;
                    end
                end
                2'd2: begin
                    step_state <= 2'd0;
                end
                default: step_state <= 2'd0;
            endcase
        end
        else begin
            step_state <= 2'd0;
            if (half_cnt == HALF_RUN - 1) begin
                cpu_clk_reg <= ~cpu_clk_reg;
                half_cnt <= 32'd0;
            end
            else begin
                half_cnt <= half_cnt + 1'b1;
            end
        end
    end

    BUFG u_cpuclk_bufg (
        .I(cpu_clk_reg),
        .O(cpu_clk)
    );

    //=================================================================
    //  CPU
    //=================================================================
    wire [31:0] imemaddr;
    wire [31:0] instr;
    wire        imemclk;

    wire [31:0] dmemaddr;
    wire [31:0] dmemdataout;
    wire [31:0] dmemdatain;
    wire        dmemrdclk;
    wire        dmemwrclk;
    wire [2:0]  dmemop;
    wire        dmemwe;
    wire [31:0] dbgdata;      // = PC

    rv32ip u_cpu (
        .clock      (cpu_clk),
        .reset      (cpu_rst),
        .imemaddr   (imemaddr),
        .imemdataout(instr),
        .imemclk    (imemclk),
        .dmemaddr   (dmemaddr),
        .dmemdataout(dmemdataout),
        .dmemdatain (dmemdatain),
        .dmemrdclk  (dmemrdclk),
        .dmemwrclk  (dmemwrclk),
        .dmemop     (dmemop),
        .dmemwe     (dmemwe),
        .dbgdata    (dbgdata)
    );

    //=================================================================
    //  Instruction memory (256 KiB, program from PROGRAM)
    //=================================================================
    imem256 #(
        .INIT_FILE(PROGRAM)
    ) u_imem (
        .clock  (imemclk),
        .we     (1'b0),
        .waddr  (imemaddr[17:2]),
        .wdata  (32'd0),
        .address(imemaddr[17:2]),
        .q      (instr)
    );

    //=================================================================
    //  Data memory + MMIO
    //=================================================================
    wire mmio = (dmemaddr[31:28] == 4'hF);

    wire [31:0] mmio_rdata = (dmemaddr == 32'hF000_0000)
                             ? {16'b0, SW}
                             : 32'd0;

    wire [31:0] mem_rdata;

    assign dmemdataout = mmio ? mmio_rdata : mem_rdata;

    wire mem_we = dmemwe & ~mmio;

    dmem128 u_dmem (
        .addr   (dmemaddr),
        .dataout(mem_rdata),
        .datain (dmemdatain),
        .rdclk  (dmemrdclk),
        .wrclk  (dmemwrclk),
        .memop  (dmemop),
        .we     (mem_we)
    );

    //=================================================================
    //  Result register and done flag
    //=================================================================
    reg [31:0] result;
    reg        done;

    always @(posedge cpu_clk or posedge cpu_rst) begin
        if (cpu_rst) begin
            result <= 32'd0;
            done   <= 1'b0;
        end
        else begin
            if (dmemwe && (dmemaddr == 32'hF000_0004))
                result <= dmemdatain;
            if (dmemwe && (dmemaddr == 32'hF000_0008))
                done   <= 1'b1;
        end
    end

    //=================================================================
    //  Display
    //=================================================================
    wire [7:0] dp = done ? 8'b0000_1000 : 8'b0000_0000;

    disp_mux #(
        .SCAN_DIV(100_000)
    ) u_disp (
        .clk  (clk_100m),
        .rst  (cpu_rst),
        .disp (result),
        .blank(8'h00),
        .dp   (dp),
        .An   (An),
        .F    (F)
    );

    assign LED = dbgdata[15:0];

endmodule

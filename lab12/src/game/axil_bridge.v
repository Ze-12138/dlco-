`timescale 1ns / 1ps
// AXI4-Lite master driven by four command registers, plus a 4-register slave.
// CPU accesses are normal MMIO (no pipeline stall):
//   0x00 ADDR, 0x04 WDATA, 0x08 CTRL (bit0 start, bit1 we), 0x0C STATUS,
//   0x10 RDATA shadow.
module axil_bridge (
    input  wire        clk,
    input  wire        reset,
    input  wire        sel,
    input  wire        we,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [2:0]  memop,
    output wire        stall,
    output wire [31:0] rdata,
    output wire [3:0]  led
);
    localparam S_IDLE = 2'd0;
    localparam S_WR   = 2'd1;
    localparam S_RD   = 2'd2;
    localparam S_RESP = 2'd3;

    reg [1:0]  state;
    reg [31:0] cmd_addr, cmd_wdata, shadow;
    reg        ctrl_start, ctrl_we, ctrl_start_q;
    reg        cmd_busy, cmd_done;
    reg [31:0] awaddr_r, wdata_r, araddr_r, rdata_r;
    reg [31:0] regs [0:3];
    reg        awvalid_r, wvalid_r, arvalid_r;
    reg        bvalid_r, rvalid_r;
    integer i;

    wire awready = 1'b1;
    wire wready  = 1'b1;
    wire arready = 1'b1;
    wire start_pulse = ctrl_start && !ctrl_start_q;

    assign stall = 1'b0;
    assign led   = regs[0][3:0];

    // CPU read mux: command/status/shadow registers.
    reg [31:0] rdata_mux;
    always @(*) begin
        case (addr[5:2])
            4'd0: rdata_mux = cmd_addr;
            4'd1: rdata_mux = cmd_wdata;
            4'd2: rdata_mux = {29'd0, ctrl_we, ctrl_start, 1'b0};
            4'd3: rdata_mux = {29'd0, 1'b0, cmd_done, cmd_busy};
            4'd4: rdata_mux = shadow;
            default: rdata_mux = 32'd0;
        endcase
    end
    assign rdata = (sel && !we) ? rdata_mux : 32'd0;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= S_IDLE;
            cmd_addr <= 0; cmd_wdata <= 0; shadow <= 0;
            ctrl_start <= 0; ctrl_we <= 0; ctrl_start_q <= 0;
            cmd_busy <= 0; cmd_done <= 0;
            awaddr_r <= 0; wdata_r <= 0; araddr_r <= 0; rdata_r <= 0;
            awvalid_r <= 0; wvalid_r <= 0; arvalid_r <= 0;
            bvalid_r <= 0; rvalid_r <= 0;
            for (i = 0; i < 4; i = i + 1) regs[i] <= 32'd0;
        end else begin
            ctrl_start_q <= ctrl_start;

            // CPU writes to command registers.
            if (sel && we) begin
                case (addr[5:2])
                    4'd0: cmd_addr  <= wdata;
                    4'd1: cmd_wdata <= wdata;
                    4'd2: begin
                        ctrl_start <= wdata[0];
                        ctrl_we    <= wdata[1];
                        if (!wdata[0]) cmd_done <= 1'b0; // clear done
                    end
                    default: ;
                endcase
            end

            // Command sequencer.
            case (state)
                S_IDLE: begin
                    if (start_pulse && !cmd_busy) begin
                        awaddr_r <= cmd_addr;
                        wdata_r  <= cmd_wdata;
                        araddr_r <= cmd_addr;
                        cmd_busy <= 1'b1;
                        cmd_done <= 1'b0;
                        if (ctrl_we) begin
                            awvalid_r <= 1'b1;
                            wvalid_r  <= 1'b1;
                            state     <= S_WR;
                        end else begin
                            arvalid_r <= 1'b1;
                            state     <= S_RD;
                        end
                    end
                end
                S_WR: begin
                    if (awready && wready) begin
                        regs[awaddr_r[3:2]] <= wdata_r;
                        awvalid_r <= 1'b0;
                        wvalid_r  <= 1'b0;
                        bvalid_r  <= 1'b1;
                        state     <= S_RESP;
                    end
                end
                S_RD: begin
                    if (arready) begin
                        rdata_r   <= regs[araddr_r[3:2]];
                        arvalid_r <= 1'b0;
                        rvalid_r  <= 1'b1;
                        state     <= S_RESP;
                    end
                end
                S_RESP: begin
                    shadow <= rdata_r;
                    bvalid_r <= 1'b0;
                    rvalid_r <= 1'b0;
                    cmd_busy <= 1'b0;
                    cmd_done <= 1'b1;
                    state    <= S_IDLE;
                end
                default: state <= S_IDLE;
            endcase
        end
    end
endmodule

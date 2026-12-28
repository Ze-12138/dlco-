// ADXL362 SPI master: mode 0, 1 MHz from clk40.  Registers follow the
// ADXL362 map: XDATA_L=0x0E, STATUS=0x0B, FILTER_CTL=0x2C, POWER_CTL=0x2D.
// Configuration sequence: standby, +/-2g 100 Hz, measurement; then poll STATUS
// bit 0 before reading the six data bytes.  The CPU is never stalled.
module adxl362_spi(
    input  wire        clk,
    input  wire        rst,
    input  wire        enable,
    input  wire [31:0] ms,
    input  wire        miso,
    output reg         mosi,
    output reg         sclk,
    output reg         csn,
    output reg         valid,
    output reg         timeout,
    output reg         sample_valid,
    output reg  signed [15:0] sample_x,
    output reg  signed [15:0] sample_y,
    output reg  signed [15:0] sample_z
);
    // ------------------------- low-level SPI byte engine -----------------
    localparam integer HALF = 20; // 40 MHz / (2*20) = 1 MHz
    reg [5:0]  div;
    reg        phase;
    reg        busy;
    reg        start;
    reg [7:0]  txd;
    reg [7:0]  tx_shift;
    reg [7:0]  rx_shift;
    reg [7:0]  rx_byte;
    reg        done;
    reg [3:0]  bits;
    (* ASYNC_REG="TRUE" *) reg [1:0] miso_sync;

    always @(posedge clk) begin
        miso_sync <= {miso_sync[0], miso};
        done <= 1'b0;
        if (rst || !enable) begin
            div <= 0; phase <= 0; busy <= 0; sclk <= 0; mosi <= 0;
            tx_shift <= 0; rx_shift <= 0; rx_byte <= 0; bits <= 0;
        end
        else if (start && !busy) begin
            busy <= 1'b1;
            div <= 0; phase <= 1'b0;
            bits <= 4'd7;
            tx_shift <= txd;
            rx_shift <= 8'd0;
            mosi <= txd[7];
            sclk <= 1'b0;
        end
        else if (busy) begin
            if (div == HALF - 1) begin
                div <= 0;
                if (!phase) begin
                    sclk <= 1'b1;
                    rx_shift <= {rx_shift[6:0], miso_sync[1]};
                    phase <= 1'b1;
                end
                else begin
                    sclk <= 1'b0;
                    phase <= 1'b0;
                    if (bits == 4'd0) begin
                        busy <= 1'b0;
                        done <= 1'b1;
                        rx_byte <= rx_shift;
                    end
                    else begin
                        bits <= bits - 4'd1;
                        mosi <= tx_shift[6];
                        tx_shift <= {tx_shift[6:0], 1'b0};
                    end
                end
            end
            else div <= div + 6'd1;
        end
    end

    // Transaction sequencer.  A transaction is command, address and then
    // data bytes; CS stays low for the entire sequence.
    localparam [2:0] OP_ID = 3'd0, OP_STBY = 3'd1, OP_FILTER = 3'd2,
                     OP_POWER = 3'd3, OP_STATUS = 3'd4, OP_DATA = 3'd5;
    reg        op_req, op_active, op_done;
    reg [2:0]  op_type;
    reg [3:0]  seq;
    reg [7:0]  id_buf[0:2];
    reg [7:0]  raw_buf[0:5];
    reg [7:0]  status_byte;
    integer i;

    function [7:0] tx_for(input [2:0] op, input [3:0] idx);
        begin
            case (op)
                OP_ID:     tx_for = (idx == 0) ? 8'h0B :
                                    (idx == 1) ? 8'h00 : 8'h00;
                OP_STBY:   tx_for = (idx == 0) ? 8'h0A :
                                    (idx == 1) ? 8'h2D : 8'h00;
                OP_FILTER: tx_for = (idx == 0) ? 8'h0A :
                                    (idx == 1) ? 8'h2C : 8'h13;
                OP_POWER:  tx_for = (idx == 0) ? 8'h0A :
                                    (idx == 1) ? 8'h2D : 8'h02;
                OP_STATUS: tx_for = (idx == 0) ? 8'h0B :
                                    (idx == 1) ? 8'h0B : 8'h00;
                OP_DATA:   tx_for = (idx == 0) ? 8'h0B :
                                    (idx == 1) ? 8'h0E : 8'h00;
                default:   tx_for = 8'h00;
            endcase
        end
    endfunction

    function [3:0] last_index(input [2:0] op);
        begin
            case (op)
                OP_ID:   last_index = 4'd4;
                OP_DATA: last_index = 4'd7;
                default: last_index = 4'd2;
            endcase
        end
    endfunction

    always @(posedge clk) begin
        start <= 1'b0;
        op_done <= 1'b0;
        if (rst) begin
            csn <= 1'b1; op_active <= 1'b0; seq <= 0;
            status_byte <= 8'h00;
        end
        else if (!enable) begin
            csn <= 1'b1;
            op_active <= 1'b0;
        end
        else if (!op_active) begin
            if (op_req) begin
                csn <= 1'b0;
                seq <= 4'd0;
                start <= 1'b1;
                txd <= tx_for(op_type, 4'd0);
                op_active <= 1'b1;
            end
        end
        else if (done) begin
            if (op_type == OP_ID && seq >= 4'd2 && seq <= 4'd4)
                id_buf[seq - 4'd2] <= rx_byte;
            if (op_type == OP_DATA && seq >= 4'd2 && seq <= 4'd7)
                raw_buf[seq - 4'd2] <= rx_byte;
            if (op_type == OP_STATUS && seq == 4'd2)
                status_byte <= rx_byte;
            if (seq == last_index(op_type)) begin
                csn <= 1'b1;
                op_active <= 1'b0;
                op_done <= 1'b1;
            end
            else begin
                seq <= seq + 4'd1;
                start <= 1'b1;
                txd <= tx_for(op_type, seq + 4'd1);
            end
        end
    end

    // ----------------------------- main FSM -----------------------------
    localparam [3:0] M_OFF = 4'd0, M_BOOT = 4'd1, M_ID = 4'd2, M_STBY = 4'd3,
                     M_FILTER = 4'd4, M_POWER = 4'd5, M_RUN = 4'd6,
                     M_STATUS = 4'd7, M_DATA = 4'd8, M_RETRY = 4'd9;
    reg [3:0]  mstate;
    reg [31:0] timer, last_good;
    wire       all_zero = ~|{raw_buf[0],raw_buf[1],raw_buf[2],raw_buf[3],raw_buf[4],raw_buf[5]};
    wire       all_ones =  &{raw_buf[0],raw_buf[1],raw_buf[2],raw_buf[3],raw_buf[4],raw_buf[5]};
    wire [15:0] x_raw = {raw_buf[1][3:0], raw_buf[0]};
    wire [15:0] y_raw = {raw_buf[3][3:0], raw_buf[2]};
    wire [15:0] z_raw = {raw_buf[5][3:0], raw_buf[4]};

    always @(posedge clk) begin
        op_req <= 1'b0;
        sample_valid <= 1'b0;
        if (rst) begin
            mstate <= M_OFF; valid <= 0; timeout <= 0; op_type <= OP_ID;
            timer <= 0; last_good <= 0; op_req <= 0;
            sample_x <= 0; sample_y <= 0; sample_z <= 0;
        end
        else if (!enable) begin
            mstate <= M_OFF; valid <= 0; timeout <= 0; op_req <= 0;
        end
        else case (mstate)
            M_OFF: begin
                valid <= 0; timeout <= 0;
                timer <= ms;
                mstate <= M_BOOT;
            end
            M_BOOT: begin
                if ((ms - timer) >= 32'd10) begin
                    op_type <= OP_ID;
                    op_req <= 1'b1;
                    mstate <= M_ID;
                end
            end
            M_ID: begin
                if (op_done) begin
                    if (id_buf[0] == 8'hAD && id_buf[1] == 8'h1D && id_buf[2] == 8'hF2) begin
                        valid <= 1; timeout <= 0;
                        op_type <= OP_STBY;
                        op_req <= 1'b1;
                        mstate <= M_STBY;
                    end
                    else begin
                        valid <= 0; timeout <= 1;
                        timer <= ms;
                        mstate <= M_RETRY;
                    end
                end
            end
            M_STBY: begin
                if (op_done) begin
                    op_type <= OP_FILTER;
                    op_req <= 1'b1;
                    mstate <= M_FILTER;
                end
            end
            M_FILTER: begin
                if (op_done) begin
                    op_type <= OP_POWER;
                    op_req <= 1'b1;
                    mstate <= M_POWER;
                end
            end
            M_POWER: begin
                if (op_done) begin
                    timer <= ms;
                    last_good <= ms;
                    mstate <= M_RUN;
                end
            end
            M_RUN: begin
                if ((ms - last_good) >= 32'd100) begin
                    valid <= 0; timeout <= 1;
                    timer <= ms;
                    mstate <= M_RETRY;
                end
                else if ((ms - timer) >= 32'd2) begin
                    op_type <= OP_STATUS;
                    op_req <= 1'b1;
                    timer <= ms;
                    mstate <= M_STATUS;
                end
            end
            M_STATUS: begin
                if (op_done) begin
                    if (status_byte[0]) begin
                        op_type <= OP_DATA;
                        op_req <= 1'b1;
                        mstate <= M_DATA;
                    end
                    else begin
                        timer <= ms;
                        mstate <= M_RUN;
                    end
                end
            end
            M_DATA: begin
                if (op_done) begin
                    if (all_zero || all_ones) begin
                        valid <= 0; timeout <= 1;
                        timer <= ms;
                        mstate <= M_RETRY;
                    end
                    else begin
                        sample_x <= $signed({{4{x_raw[11]}}, x_raw[11:0]});
                        sample_y <= $signed({{4{y_raw[11]}}, y_raw[11:0]});
                        sample_z <= $signed({{4{z_raw[11]}}, z_raw[11:0]});
                        sample_valid <= 1'b1;
                        timeout <= 0;
                        valid <= 1'b1;
                        last_good <= ms;
                        timer <= ms;
                        mstate <= M_RUN;
                    end
                end
            end
            M_RETRY: begin
                if ((ms - timer) >= 32'd1000) begin
                    op_type <= OP_ID;
                    op_req <= 1'b1;
                    mstate <= M_ID;
                end
            end
            default: mstate <= M_OFF;
        endcase
    end
endmodule

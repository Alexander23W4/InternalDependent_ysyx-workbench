`timescale 1ns/1ns

module ysyx_26040135_AXI_ICACHE (

    input clock, 
    input reset,

    input fetch_valid,
    output logic instr_valid,   
    output logic [31:0] instr,
    output logic [1:0] fetch_error,
    input [31:0] fetch_addr,

    output  logic [31:0] mbus_araddr,
    output  logic [3:0]  mbus_arid,
    output  logic [7:0]  mbus_arlen,
    output  logic [2:0]  mbus_arsize,
    output  logic [1:0]  mbus_arburst,
    output  logic        mbus_arvalid,
    input   logic        mbus_arready,
    input   logic [31:0] mbus_rdata,
    input   logic [3:0]  mbus_rid,
    input   logic [1:0]  mbus_rresp,
    input   logic        mbus_rlast,
    input   logic        mbus_rvalid,
    output  logic        mbus_rready,

    input icache_flush
);

    typedef enum logic [1:0]{ 
        IDLE, MISS_AR, MISS_R
    } state_t;
    state_t state, next;


    always @( posedge clock or posedge reset ) begin
        if(reset) begin
            state <= IDLE;
        end else begin
            state <= next;
        end
    end

    always @(*) begin
        next = state;

        mbus_arvalid = 1'b0;
        mbus_araddr = fetch_addr;
        mbus_arid = 4'b0000;
        mbus_arlen = 8'b0;   // burst拍
        mbus_arsize = 3'b010;    // 每拍 4 字节
        mbus_arburst = 2'b01;   // INCR: 地址递增突发  
        mbus_rready = 1'b0;

        instr_valid = 1'b0;
        fetch_error = 2'b00;
        instr = 32'b0;

        case (state)
            IDLE: begin
                if(fetch_valid) begin
                    if(fetch_addr[1:0] != 2'b00) begin
                        instr_valid = 1'b1;
                        fetch_error = 2'b01;
                    end
                    else begin
                        next = MISS_AR;
                    end
                end
            end

            MISS_AR: begin
                mbus_arvalid = 1'b1;
                if(mbus_arready) begin
                    next = MISS_R;
                end
            end

            MISS_R: begin
                mbus_rready = 1'b1;
                if(mbus_rvalid) begin
                    instr_valid = 1'b1;
                    instr = mbus_rdata;
                    fetch_error = (mbus_rresp == 2'b00) ? 2'b00 : 2'b10;
                    next = IDLE;
                end
            end

            default: ;
        endcase
    end

endmodule






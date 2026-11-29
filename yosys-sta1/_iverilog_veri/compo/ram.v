`timescale 1ns/1ns


module ysyx_26040135_AXI_RAM #(
    parameter ADDR_WIDTH = 32,                        // 字节地址位宽(默认 1MB)
    parameter MEM_INIT   = 0,                         // 1 = 用 $readmemh 初始化
    parameter MEM_FILE   = "ram_init.hex"             // 镜像文件(objcopy -O verilog)
) (
    input  wire        clock,
    input  wire        reset,

    // ---------------- 读通道 ----------------
    input  wire [31:0] bus_araddr,
    input  wire [3:0]  bus_arid,
    input  wire [7:0]  bus_arlen,
    input  wire [2:0]  bus_arsize,
    input  wire [1:0]  bus_arburst,
    input  wire        bus_arvalid,
    output reg         bus_arready,

    output reg  [31:0] bus_rdata,
    output wire [3:0]  bus_rid,
    output wire [1:0]  bus_rresp,
    output reg         bus_rlast,
    output reg         bus_rvalid,
    input  wire        bus_rready,

    // ---------------- 写通道 ----------------
    input  wire [31:0] bus_awaddr,
    input  wire [3:0]  bus_awid,
    input  wire [7:0]  bus_awlen,
    input  wire [2:0]  bus_awsize,
    input  wire [1:0]  bus_awburst,
    input  wire        bus_awvalid,
    output reg         bus_awready,

    input  wire [31:0] bus_wdata,
    input  wire [3:0]  bus_wstrb,
    input  wire        bus_wlast,
    input  wire        bus_wvalid,
    output reg         bus_wready,

    output wire [3:0]  bus_bid,
    output wire [1:0]  bus_bresp,
    output reg         bus_bvalid,
    input  wire        bus_bready
);

    // ------------------------- 字节编址存储体 -------------------------
    localparam MEM_BYTES = (1 << ADDR_WIDTH);
    localparam MASK      = MEM_BYTES - 1;

    reg [7:0] mem [0:MEM_BYTES-1];

    integer i;
    initial begin
        for (i = 0; i < MEM_BYTES; i = i + 1) mem[i] = 8'h00;
        if (MEM_INIT) $readmemh(MEM_FILE, mem);       // 装载 objcopy 生成的镜像
    end

    // 地址取低位字节偏移（flash / SDRAM / SRAM 会按低位别名，见文件头说明）
    wire [ADDR_WIDTH-1:0] r_base = bus_araddr[ADDR_WIDTH-1:0];
    wire [ADDR_WIDTH-1:0] w_base = bus_awaddr[ADDR_WIDTH-1:0];

    // 小端：低地址字节放在低 8 位
    wire [31:0] r_word_new = { mem[(r_base + 3) & MASK], mem[(r_base + 2) & MASK],
                               mem[(r_base + 1) & MASK], mem[ r_base        ] };

    // ------------------------- 读通道 -------------------------
    localparam R_IDLE = 1'b0, R_DATA = 1'b1;

    reg        rstate;
    reg [31:0] raddr_q;
    reg [31:0] rdata_q;
    reg [3:0]  rid_q;
    reg [7:0]  rlen_q;      // 剩余拍数，0 = 最后一拍

    wire [ADDR_WIDTH-1:0] r_q = raddr_q[ADDR_WIDTH-1:0];
    wire [31:0] r_word_q = { mem[(r_q + 3) & MASK], mem[(r_q + 2) & MASK],
                             mem[(r_q + 1) & MASK], mem[ r_q        ] };

    always @(posedge clock or posedge reset) begin
        if (reset) begin
            rstate  <= R_IDLE;
            raddr_q <= 32'h0;
            rdata_q <= 32'h0;
            rid_q   <= 4'h0;
            rlen_q  <= 8'h0;
        end else begin
            case (rstate)
                R_IDLE: begin
                    if (bus_arvalid) begin
                        raddr_q <= bus_araddr;
                        rdata_q <= r_word_new;
                        rid_q   <= bus_arid;
                        rlen_q  <= bus_arlen;
                        rstate  <= R_DATA;
                    end
                end

                R_DATA: begin
                    if (bus_rvalid && bus_rready) begin
                        if (rlen_q == 8'h00) begin
                            rstate <= R_IDLE;                       // 突发结束
                        end else begin
                            rlen_q  <= rlen_q - 8'h01;
                            raddr_q <= raddr_q + 32'd4;             // INCR: 每拍 +4
                            rdata_q <= { mem[(r_q + 7) & MASK], mem[(r_q + 6) & MASK],
                                         mem[(r_q + 5) & MASK], mem[(r_q + 4) & MASK] };
                        end
                    end
                end
            endcase
        end
    end

    always @(*) begin
        bus_arready = (rstate == R_IDLE);
        bus_rvalid  = (rstate == R_DATA);
        bus_rdata   = rdata_q;
        bus_rlast   = (rstate == R_DATA) && (rlen_q == 8'h00);
    end

    assign bus_rid   = rid_q;
    assign bus_rresp = 2'b00;                   // 永远 OKAY

    // ------------------------- 写通道 -------------------------
    // 简单实现：先收 AW，再收 W（master 每拍 aw/w 一起拉高，不会死锁）
    localparam W_IDLE = 2'd0, W_DATA = 2'd1, W_RESP = 2'd2;

    reg [1:0]  wstate;
    reg [31:0] waddr_q;
    reg [3:0]  wid_q;
    reg [7:0]  wlen_q;

    wire [ADDR_WIDTH-1:0] w_q = waddr_q[ADDR_WIDTH-1:0];

    always @(posedge clock or posedge reset) begin
        if (reset) begin
            wstate  <= W_IDLE;
            waddr_q <= 32'h0;
            wid_q   <= 4'h0;
            wlen_q  <= 8'h0;
        end else begin
            case (wstate)
                W_IDLE: begin
                    if (bus_awvalid) begin
                        waddr_q <= bus_awaddr;
                        wid_q   <= bus_awid;
                        wlen_q  <= bus_awlen;
                        wstate  <= W_DATA;
                    end
                end

                W_DATA: begin
                    if (bus_wvalid) begin
                        // 按 wstrb 写字节
                        if (bus_wstrb[0]) mem[ w_q        ] <= bus_wdata[7:0];
                        if (bus_wstrb[1]) mem[(w_q + 1) & MASK] <= bus_wdata[15:8];
                        if (bus_wstrb[2]) mem[(w_q + 2) & MASK] <= bus_wdata[23:16];
                        if (bus_wstrb[3]) mem[(w_q + 3) & MASK] <= bus_wdata[31:24];

                        if (bus_wlast || wlen_q == 8'h00) begin
                            wstate <= W_RESP;
                        end else begin
                            waddr_q <= waddr_q + 32'd4;             // INCR: 每拍 +4
                            wlen_q  <= wlen_q - 8'h01;
                        end
                    end
                end

                W_RESP: begin
                    if (bus_bvalid && bus_bready) wstate <= W_IDLE;
                end

                default: wstate <= W_IDLE;
            endcase
        end
    end

    always @(*) begin
        bus_awready = (wstate == W_IDLE);
        bus_wready  = (wstate == W_DATA);
        bus_bvalid  = (wstate == W_RESP);
    end

    assign bus_bid   = wid_q;
    assign bus_bresp = 2'b00;                   // 永远 OKAY

endmodule

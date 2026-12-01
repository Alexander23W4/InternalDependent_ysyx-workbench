`timescale 1ns/1ns
// ---------------------------------------------------------------------------
// ysyx_26040135_AXI_RAM : 仿真用行为级存储器(AXI4 从设备, 字节编址)
//   - $readmemh 装载 objcopy -O verilog 的镜像(--adjust-vma 到 0)
//   - 读: AR 握手后单拍/突发返回(INCR)
//   - 写: AW 与 W 独立接收(awready/wready 为"空闲即 ready"), 两者都到齐后写内存并回 B
//   - 仿真专用: 0x1000_0000 当串口输出, 0x1000_0005 返回 0x20(THR empty)
// ---------------------------------------------------------------------------
module ysyx_26040135_AXI_RAM #(
    parameter ADDR_WIDTH = 20,
    parameter MEM_INIT   = 1,
    parameter MEM_FILE   = "ram_init.hex"
) (
    input  wire        clock,
    input  wire        reset,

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

    input  wire [31:0] bus_awaddr,
    input  wire [3:0]  bus_awid,
    input  wire [7:0]  bus_awlen,
    input  wire [2:0]  bus_awsize,
    input  wire [1:0]  bus_awburst,
    input  wire        bus_awvalid,
    output wire        bus_awready,
    input  wire [31:0] bus_wdata,
    input  wire [3:0]  bus_wstrb,
    input  wire        bus_wlast,
    input  wire        bus_wvalid,
    output wire        bus_wready,
    output wire [3:0]  bus_bid,
    output wire [1:0]  bus_bresp,
    output reg         bus_bvalid,
    input  wire        bus_bready
);

    localparam MEM_BYTES = (1 << ADDR_WIDTH);
    localparam MASK      = MEM_BYTES - 1;

    reg [7:0] mem [0:MEM_BYTES-1];

    integer i;
    initial begin
        for (i = 0; i < MEM_BYTES; i = i + 1) mem[i] = 8'h00;
        if (MEM_INIT) $readmemh(MEM_FILE, mem);
    end

    function [31:0] rd_word(input [ADDR_WIDTH-1:0] a);
        rd_word = { mem[(a + 3) & MASK], mem[(a + 2) & MASK], mem[(a + 1) & MASK], mem[a] };
    endfunction

    // ======================= 读通道 =======================
    localparam R_IDLE = 1'b0, R_DATA = 1'b1;
    reg        rstate;
    reg [31:0] raddr_q;
    reg [7:0]  rlen_q;

    always @(posedge clock or posedge reset) begin
        if (reset) begin
            rstate      <= R_IDLE;
            bus_arready <= 1'b1;
            bus_rvalid  <= 1'b0;
            bus_rlast   <= 1'b0;
            bus_rdata   <= 32'h0;
            raddr_q     <= 32'h0;
            rlen_q      <= 8'h0;
        end else begin
            case (rstate)
                R_IDLE: begin
                    if (bus_arvalid) begin
                        bus_arready <= 1'b0;
                        // ⭐ 读数据要按"字对齐"返回, 字节选择由 LSU 用 addr[1:0] 自己做
                        raddr_q     <= {{(32-ADDR_WIDTH){1'b0}}, bus_araddr[ADDR_WIDTH-1:2], 2'b00};
                        rlen_q      <= bus_arlen;
                        bus_rvalid  <= 1'b1;
                        bus_rlast   <= (bus_arlen == 8'h00);
                        // 仿真专用: UART 状态寄存器
                        if (bus_araddr[31:16] == 16'h1000)
                            bus_rdata <= (bus_araddr[7:0] == 8'h05) ? 32'h0000_0020 : 32'h0;
                        else
                            bus_rdata <= rd_word({bus_araddr[ADDR_WIDTH-1:2], 2'b00});
                        rstate      <= R_DATA;
                    end
                end
                R_DATA: begin
                    if (bus_rvalid && bus_rready) begin
                        if (rlen_q == 8'h00) begin
                            bus_rvalid  <= 1'b0;
                            bus_rlast   <= 1'b0;
                            bus_arready <= 1'b1;
                            rstate      <= R_IDLE;
                        end else begin
                            raddr_q    <= raddr_q + 32'd4;
                            rlen_q     <= rlen_q - 8'h01;
                            bus_rdata  <= rd_word(raddr_q[ADDR_WIDTH-1:0] + 4);
                            bus_rlast  <= (rlen_q == 8'h01);
                        end
                    end
                end
            endcase
        end
    end

    assign bus_rid   = 4'h0;
    assign bus_rresp = 2'h0;

    // ======================= 写通道: AW / W 各自独立 =======================
    reg aw_done, w_done;
    reg [31:0] waddr_q, wdata_q;
    reg [3:0]  wstrb_q;

    assign bus_awready = !aw_done;
    assign bus_wready  = !w_done;

    always @(posedge clock or posedge reset) begin
        if (reset) begin
            aw_done    <= 1'b0;
            w_done     <= 1'b0;
            bus_bvalid <= 1'b0;
            waddr_q    <= 32'h0;
            wdata_q    <= 32'h0;
            wstrb_q    <= 4'h0;
        end else begin
            if (bus_awvalid && bus_awready) begin
                // ⭐ 写也要按字对齐: LSU 已经把数据按 addr[1:0] 移位并给出 wstrb,
                //    这里若再用未对齐地址写, 会把偏移算两次 -> 字节写到错地方
                waddr_q <= {bus_awaddr[31:2], 2'b00};   // 只对齐低 2 位, 高位保留(要用来判断 UART)
                aw_done <= 1'b1;
            end
            if (bus_wvalid && bus_wready) begin
                wdata_q <= bus_wdata;
                wstrb_q <= bus_wstrb;
                w_done  <= 1'b1;
            end
            if (aw_done && w_done) begin
                if (waddr_q[31:16] == 16'h1000) begin
                    $write("%c", wdata_q[7:0]);
                    $fflush;
                end else begin
                    if (wstrb_q[0]) mem[ waddr_q[ADDR_WIDTH-1:0]                    ] <= wdata_q[7:0];
                    if (wstrb_q[1]) mem[(waddr_q[ADDR_WIDTH-1:0] + 1) & MASK        ] <= wdata_q[15:8];
                    if (wstrb_q[2]) mem[(waddr_q[ADDR_WIDTH-1:0] + 2) & MASK        ] <= wdata_q[23:16];
                    if (wstrb_q[3]) mem[(waddr_q[ADDR_WIDTH-1:0] + 3) & MASK        ] <= wdata_q[31:24];
                end
                aw_done    <= 1'b0;
                w_done     <= 1'b0;
                bus_bvalid <= 1'b1;
            end
            if (bus_bvalid && bus_bready) bus_bvalid <= 1'b0;
        end
    end

    assign bus_bid   = 4'h0;
    assign bus_bresp = 2'h0;

endmodule

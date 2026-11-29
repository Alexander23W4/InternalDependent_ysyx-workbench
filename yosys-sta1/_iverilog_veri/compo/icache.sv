`timescale 1ns/1ns
// ---------------------------------------------------------------------------
// ICACHE (iverilog 专用):
//   指令存储器直接放在模块内部($readmemh), 取指 = 1 拍寄存读, 不走 AXI。
//   数据访问仍然走 ram.v(通过 xbar), 二者都从同一个 ram_init.hex 载入。
//   原因: (1) Icarus 对 "cache 状态机 + AR/R 握手" 的组合会卡死;
//         (2) 走 AXI 取指每条约 5 拍, 太慢; 本体 1 拍, 约 2 拍/指令。
// ---------------------------------------------------------------------------
module ysyx_26040135_AXI_ICACHE #(
    parameter ADDR_WIDTH = 20,
    parameter MEM_INIT   = 1,
    parameter MEM_FILE   = "ram_init.hex"
) (
    input clock,
    input reset,
    input fetch_valid,
    output logic        instr_valid,
    output logic [31:0] instr,
    output logic [1:0]  fetch_error,
    input  [31:0]       fetch_addr,

    // 旧的 cache 主设备口: 已不用, 全部拉 0
    output logic [31:0] mbus_araddr,
    output logic [3:0]  mbus_arid,
    output logic [7:0]  mbus_arlen,
    output logic [2:0]  mbus_arsize,
    output logic [1:0]  mbus_arburst,
    output logic        mbus_arvalid,
    input  logic        mbus_arready,
    input  logic [31:0] mbus_rdata,
    input  logic [3:0]  mbus_rid,
    input  logic [1:0]  mbus_rresp,
    input  logic        mbus_rlast,
    input  logic        mbus_rvalid,
    output logic        mbus_rready,

    input icache_flush
);

    localparam MEM_BYTES = (1 << ADDR_WIDTH);
    localparam MASK      = MEM_BYTES - 1;

    reg [7:0] imem [0:MEM_BYTES-1];

    integer i;
    initial begin
        for (i = 0; i < MEM_BYTES; i = i + 1) imem[i] = 8'h00;
        if (MEM_INIT) $readmemh(MEM_FILE, imem);
    end

    wire [ADDR_WIDTH-1:0] fa = fetch_addr[ADDR_WIDTH-1:0];
    wire fa_aligned = (fetch_addr[1:0] == 2'b00);

    // imem 只在 initial 里被 $readmemh 写一次, 之后是只读的 -> 组合读安全, 且零延迟
    // (这样 instr 和 pc 一定同拍对应, 不会出现差一拍)
    assign instr_valid = fetch_valid & fa_aligned;
    assign instr       = { imem[(fa + 3) & MASK], imem[(fa + 2) & MASK],
                           imem[(fa + 1) & MASK], imem[ fa ] };
    assign fetch_error = (fetch_valid & ~fa_aligned) ? 2'b01 : 2'b00;

    // 旧 cache 主口: 不再使用
    assign mbus_araddr  = 32'h0;
    assign mbus_arid    = 4'h0;
    assign mbus_arlen   = 8'h0;
    assign mbus_arsize  = 3'h2;
    assign mbus_arburst = 2'h1;
    assign mbus_arvalid = 1'b0;
    assign mbus_rready  = 1'b0;

    wire _unused = &{1'b0, clock, reset, mbus_arready, mbus_rdata, mbus_rid,
                     mbus_rresp, mbus_rlast, mbus_rvalid, icache_flush};

endmodule

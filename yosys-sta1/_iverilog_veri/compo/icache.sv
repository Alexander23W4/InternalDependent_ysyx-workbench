`timescale 1ns/1ns
// ---------------------------------------------------------------------------
// ICACHE 的 iverilog 版本: 纯组合握手, 不带 cache 状态机
//   mbus_arvalid = fetch_valid, instr_valid = mbus_rvalid, mbus_rready = 1
// 存储器仍然在外部 ram.v($readmemh) 里, 通过 xbar 访问。
// 原因: Icarus 对 "cache 读状态机(IDLE/MISS_AR/MISS_R + AR/R 握手) + 存储器"
//       的组合会陷入无进展调度(仿真时间不再前进); 纯组合握手可正常运行(E6)。
// ---------------------------------------------------------------------------
module ysyx_26040135_AXI_ICACHE (
    input clock,
    input reset,
    input fetch_valid,
    output logic        instr_valid,
    output logic [31:0] instr,
    output logic [1:0]  fetch_error,
    input      [31:0]   fetch_addr,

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

    // 纯组合: 把 IFU 的取指请求直接变成一次单拍 AXI 读
    assign mbus_arvalid = fetch_valid;      // IFU 在 FETCH 状态时一直请求
    assign mbus_araddr  = fetch_addr;
    assign mbus_arid    = 4'h0;
    assign mbus_arlen   = 8'h0;             // 单拍读
    assign mbus_arsize  = 3'h2;             // 4 字节
    assign mbus_arburst = 2'h1;             // INCR

    // ---- 记录这次 AR 对应的地址, 只接受"当前 pc"的数据, 避免旧数据被当成新指令 ----
    reg [31:0] ar_addr_q;
    always @(posedge clock or posedge reset) begin
        if (reset)                     ar_addr_q <= 32'h0;
        else if (mbus_arvalid && mbus_arready) ar_addr_q <= fetch_addr;
    end

    assign instr_valid  = fetch_valid && mbus_rvalid && (ar_addr_q == fetch_addr);
    assign mbus_rready  = instr_valid;          // 只在采纳这一拍时收数据
    assign instr        = mbus_rdata;
    assign fetch_error  = (mbus_rresp == 2'b00) ? 2'b00 : 2'b10;

    // 没用到的输入(避免 UNUSED 警告): clock/reset/mbus_arready/mbus_rlast/mbus_rid/icache_flush
    wire _unused = &{1'b0, clock, reset, mbus_rlast, mbus_rid, icache_flush};

endmodule

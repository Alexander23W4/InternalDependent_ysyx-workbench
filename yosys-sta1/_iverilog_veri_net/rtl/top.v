`timescale 1ns/1ns

//-----------------------------------------------------------------
// 网表仿真 TB: 门级网表 ysyx_26040135 + 外部 AXI RAM + 外部 ICache(imem)
//   - 网表端口是向量形式 (SYN_GEN_VECTOR_SIGNAL=1 综合出来的)
//   - ram / icache 已从 CPU 内部提出来, 在这里例化
//   - 不能再用 dut.xxx 这种层次引用(网表内部没有可读层次)
//-----------------------------------------------------------------
module top;

    parameter TRACE_N   = 50;           // 前 N 条取指地址打印
    parameter CLK_HALF  = 5;            // 100MHz

    parameter WAVE_EN    = 0;
    parameter WAVE_START = 0;
    parameter WAVE_END   = 0;

    parameter MAX_CYC    = 14000;    // 总看门狗
    parameter STUCK_CYC  = 20000;       // 取指地址连续不变这么多拍 -> 认为跑完/卡死
    parameter DEBUG_CYC  = 0;           // >0 时打印前这么多拍的 pc
    parameter TRACE_FROM = 0;           // 打印 cyc 落在 [TRACE_FROM, TRACE_TO] 内的取指地址
    parameter TRACE_TO   = 14000;           // 0 = 关闭

    // ------------------------- 时钟 / 复位 -------------------------
    reg clock        = 1'b0;
    reg reset        = 1'b1;
    reg io_interrupt = 1'b0;

    always #CLK_HALF clock = ~clock;

    // ------------------------- CPU <-> RAM (AXI4) -------------------------
    wire [31:0] m_araddr, m_awaddr, m_wdata, m_rdata;
    wire [3:0]  m_arid, m_awid, m_wstrb, m_rid, m_bid;
    wire [7:0]  m_arlen, m_awlen;
    wire [2:0]  m_arsize, m_awsize;
    wire [1:0]  m_arburst, m_awburst, m_rresp, m_bresp;
    wire        m_arvalid, m_arready, m_rvalid, m_rready, m_rlast;
    wire        m_awvalid, m_awready, m_wvalid, m_wready, m_wlast, m_bvalid, m_bready;

    // ------------------------- CPU <-> ICache -------------------------
    // 取指握手
    wire        ic_fetch_valid, ic_instr_valid, ic_flush;
    wire [31:0] ic_fetch_addr, ic_instr;
    wire [1:0]  ic_fetch_error;

    // ICache 的 AXI 读通道
    wire [31:0] ic_araddr, ic_rdata;
    wire [3:0]  ic_arid, ic_rid;
    wire [7:0]  ic_arlen;
    wire [2:0]  ic_arsize;
    wire [1:0]  ic_arburst, ic_rresp;
    wire        ic_arvalid, ic_arready, ic_rvalid, ic_rready, ic_rlast;

    // ICache 的 AXI 写通道: 本 TB 的 ICache 是纯 imem(ROM), 不会有写请求 -> 拉空闲
    wire [31:0] ic_awaddr = 32'h0;
    wire [3:0]  ic_awid   = 4'h0;
    wire [7:0]  ic_awlen  = 8'h0;
    wire [2:0]  ic_awsize = 3'h2;
    wire [1:0]  ic_awburst= 2'h1;
    wire        ic_awvalid= 1'b0;
    wire [31:0] ic_wdata  = 32'h0;
    wire [3:0]  ic_wstrb  = 4'h0;
    wire        ic_wlast  = 1'b0;
    wire        ic_wvalid = 1'b0;
    wire        ic_bready = 1'b1;

    // ------------------------- 待测设计(门级网表) -------------------------
    ysyx_26040135 dut (
        .clock        (clock),
        .reset        (reset),
        .io_interrupt (io_interrupt),

        // AXI4 master -> 外部 RAM
        .io_master_awvalid (m_awvalid),
        .io_master_awready (m_awready),
        .io_master_awid    (m_awid),
        .io_master_awaddr  (m_awaddr),
        .io_master_awlen   (m_awlen),
        .io_master_awsize  (m_awsize),
        .io_master_awburst (m_awburst),
        .io_master_wvalid  (m_wvalid),
        .io_master_wready  (m_wready),
        .io_master_wdata   (m_wdata),
        .io_master_wstrb   (m_wstrb),
        .io_master_wlast   (m_wlast),
        .io_master_bvalid  (m_bvalid),
        .io_master_bready  (m_bready),
        .io_master_bid     (m_bid),
        .io_master_bresp   (m_bresp),
        .io_master_arvalid (m_arvalid),
        .io_master_arready (m_arready),
        .io_master_arid    (m_arid),
        .io_master_araddr  (m_araddr),
        .io_master_arlen   (m_arlen),
        .io_master_arsize  (m_arsize),
        .io_master_arburst (m_arburst),
        .io_master_rvalid  (m_rvalid),
        .io_master_rready  (m_rready),
        .io_master_rid     (m_rid),
        .io_master_rdata   (m_rdata),
        .io_master_rresp   (m_rresp),
        .io_master_rlast   (m_rlast),

        // AXI4 slave: 本 TB 不用
        .io_slave_awvalid  (1'b0),
        .io_slave_awready  (),
        .io_slave_awid     (4'h0),
        .io_slave_awaddr   (32'h0),
        .io_slave_awlen    (8'h0),
        .io_slave_awsize   (3'h0),
        .io_slave_awburst  (2'h0),
        .io_slave_wvalid   (1'b0),
        .io_slave_wready   (),
        .io_slave_wdata    (32'h0),
        .io_slave_wstrb    (4'h0),
        .io_slave_wlast    (1'b0),
        .io_slave_bvalid   (),
        .io_slave_bready   (1'b0),
        .io_slave_bid      (),
        .io_slave_bresp    (),
        .io_slave_arvalid  (1'b0),
        .io_slave_arready  (),
        .io_slave_arid     (4'h0),
        .io_slave_araddr   (32'h0),
        .io_slave_arlen    (8'h0),
        .io_slave_arsize   (3'h0),
        .io_slave_arburst  (2'h0),
        .io_slave_rvalid   (),
        .io_slave_rready   (1'b0),
        .io_slave_rid      (),
        .io_slave_rdata    (),
        .io_slave_rresp    (),
        .io_slave_rlast    (),

        // 取指: CPU -> ICache
        .io_icache_fetch_valid (ic_fetch_valid),
        .io_icache_fetch_addr  (ic_fetch_addr),
        .io_icache_flush       (ic_flush),
        // ICache -> CPU
        .io_icache_instr_valid (ic_instr_valid),
        .io_icache_instr       (ic_instr),
        .io_icache_fetch_error (ic_fetch_error),

        // ICache AXI 读通道
        .io_icache_araddr  (ic_araddr),
        .io_icache_arid    (ic_arid),
        .io_icache_arlen   (ic_arlen),
        .io_icache_arsize  (ic_arsize),
        .io_icache_arburst (ic_arburst),
        .io_icache_arvalid (ic_arvalid),
        .io_icache_rready  (ic_rready),
        .io_icache_arready (ic_arready),
        .io_icache_rdata   (ic_rdata),
        .io_icache_rid     (ic_rid),
        .io_icache_rresp   (ic_rresp),
        .io_icache_rlast   (ic_rlast),
        .io_icache_rvalid  (ic_rvalid),

        // ICache AXI 写通道(空闲)
        .io_icache_awaddr  (ic_awaddr),
        .io_icache_awid    (ic_awid),
        .io_icache_awlen   (ic_awlen),
        .io_icache_awsize  (ic_awsize),
        .io_icache_awburst (ic_awburst),
        .io_icache_awvalid (ic_awvalid),
        .io_icache_wdata   (ic_wdata),
        .io_icache_wstrb   (ic_wstrb),
        .io_icache_wlast   (ic_wlast),
        .io_icache_wvalid  (ic_wvalid),
        .io_icache_bready  (ic_bready)
    );

    // ------------------------- 外部 RAM -------------------------
    ysyx_26040135_AXI_RAM #(
        .ADDR_WIDTH (20),                   // 1MB
        .MEM_INIT   (1),
        .MEM_FILE   ("ram_init.hex")
    ) u_ram (
        .clock      (clock),
        .reset      (reset),

        .bus_araddr (m_araddr),
        .bus_arid   (m_arid),
        .bus_arlen  (m_arlen),
        .bus_arsize (m_arsize),
        .bus_arburst(m_arburst),
        .bus_arvalid(m_arvalid),
        .bus_arready(m_arready),
        .bus_rdata  (m_rdata),
        .bus_rid    (m_rid),
        .bus_rresp  (m_rresp),
        .bus_rlast  (m_rlast),
        .bus_rvalid (m_rvalid),
        .bus_rready (m_rready),

        .bus_awaddr (m_awaddr),
        .bus_awid   (m_awid),
        .bus_awlen  (m_awlen),
        .bus_awsize (m_awsize),
        .bus_awburst(m_awburst),
        .bus_awvalid(m_awvalid),
        .bus_awready(m_awready),

        .bus_wdata  (m_wdata),
        .bus_wstrb  (m_wstrb),
        .bus_wlast  (m_wlast),
        .bus_wvalid (m_wvalid),
        .bus_wready (m_wready),

        .bus_bid    (m_bid),
        .bus_bresp  (m_bresp),
        .bus_bvalid (m_bvalid),
        .bus_bready (m_bready)
    );

    // ------------------------- 外部 ICache (imem) -------------------------
    ysyx_26040135_AXI_ICACHE #(
        .ADDR_WIDTH (20),
        .MEM_INIT   (1),
        .MEM_FILE   ("ram_init.hex")
    ) u_icache (
        .clock       (clock),
        .reset       (reset),

        .fetch_valid (ic_fetch_valid),
        .fetch_addr  (ic_fetch_addr),
        .icache_flush(ic_flush),

        .instr_valid (ic_instr_valid),
        .instr       (ic_instr),
        .fetch_error (ic_fetch_error),

        .mbus_araddr (ic_araddr),
        .mbus_arid   (ic_arid),
        .mbus_arlen  (ic_arlen),
        .mbus_arsize (ic_arsize),
        .mbus_arburst(ic_arburst),
        .mbus_arvalid(ic_arvalid),
        .mbus_arready(ic_arready),
        .mbus_rdata  (ic_rdata),
        .mbus_rid    (ic_rid),
        .mbus_rresp  (ic_rresp),
        .mbus_rlast  (ic_rlast),
        .mbus_rvalid (ic_rvalid),
        .mbus_rready (ic_rready)
    );

    // ------------------------- X 检查 -------------------------
    parameter CHECK_X = 1;
    reg x_done = 1'b0;
    // 只在对应 valid 有效时检查: 写通道在第一次写之前是 X 属正常
    // 只盯"取指地址"变 X: 访存地址偶发 X 可能是流水线里被丢弃的推测访问(RTL 仿真里也有), 不是致命问题
    wire any_x = ((ic_fetch_valid === 1'b1) && (^{ic_fetch_addr} === 1'bx));

    // ------------------------- 运行控制 -------------------------
    integer    cyc       = 0;
    integer    stuck     = 0;
    reg [31:0] last_addr = 32'hffff_ffff;

    always @(posedge clock) begin
        if (!reset) begin

            // ---- 波形 ----
            if (WAVE_EN && cyc == WAVE_START) begin
                // 网表内部是门级线网, 不 dump; 只看 TB 顶层信号 + 两个存储器的握手
                $dumpvars(1, top);
                $display("[TB] 开始 dump 波形 (cyc=%0d)", cyc);
            end
            if (WAVE_EN) $dumpflush;
            if (WAVE_EN && WAVE_END != 0 && cyc == WAVE_END) begin
                $dumpoff; $dumpflush;
                $display("[TB] 到达 WAVE_END=%0d, 停止", WAVE_END);
                $finish;
            end

            // ---- X 检查 ----
            if (CHECK_X && !x_done && any_x) begin
                x_done <= 1'b1;
                $display("[X] cyc=%0d", cyc);
                $display("[X]   ic_fetch_addr = %b", ic_fetch_addr);
                $display("[X]   ic_instr      = %b", ic_instr);
                $display("[X]   m_araddr      = %b", m_araddr);
                $display("[X]   m_awaddr      = %b", m_awaddr);
                $display("[X]   m_wdata       = %b", m_wdata);
                $display("[X]   ic_araddr     = %b", ic_araddr);
                $finish;
            end

            // ---- 取指轨迹 ----
            if (DEBUG_CYC != 0 && cyc < DEBUG_CYC && ic_fetch_valid)
                $display("[TB] cyc=%0d fetch pc=%08x", cyc, ic_fetch_addr);
            if (TRACE_TO != 0 && cyc >= TRACE_FROM && cyc <= TRACE_TO)
                $display("[TB] cyc=%0d pc=%08x valid=%b", cyc, ic_fetch_addr, ic_fetch_valid);

            // ---- 结束判断: 取指地址长期不变(ebreak/halt 后的死循环) ----
            if (ic_fetch_valid && ic_fetch_addr == last_addr) stuck <= stuck + 1;
            else stuck <= 0;
            last_addr <= ic_fetch_addr;

            if (stuck > STUCK_CYC) begin
                $display("[TB] 取指地址停在 %08x 超过 %0d 拍, 结束仿真", ic_fetch_addr, STUCK_CYC);
                $display("[TB]   cyc = %0d", cyc);
                if (WAVE_EN) begin $dumpoff; $dumpflush; end
                $finish;
            end

            // ---- 总看门狗 ----
            if (cyc >= MAX_CYC) begin
                $display("[TB] 到达 MAX_CYC=%0d, 结束仿真 (pc=%08x)", MAX_CYC, ic_fetch_addr);
                if (WAVE_EN) begin $dumpoff; $dumpflush; end
                $finish;
            end

            cyc <= cyc + 1;
            // $display("[TB] cyc=%0d  pc=%08x", cyc, ic_fetch_addr);
        end
    end

    initial begin
        if (WAVE_EN) $dumpfile("wave.vcd");
        $display("[TB] 网表仿真开始 (ysyx_26040135.netlist.v + AXI RAM + imem ICache)");
        #100;
        reset = 1'b0;
        $display("[TB] reset 释放");
    end

endmodule

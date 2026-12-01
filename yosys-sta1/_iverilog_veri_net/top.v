
`timescale 1ns/1ns

module top;

    parameter TRACE_N   = 50;           // 前 N 条 pc 打印出来
    parameter CLK_HALF  = 5;            // 时钟半周期(ns), 5 -> 100MHz

    // ---- 波形控制（Makefile 的 WAVE_EN/WAVE_START/WAVE_END 通过 -Ptop.xxx 传入）----
    parameter WAVE_EN    = 0;           // 1 = 生成 wave.vcd, 0 = 不生成
    parameter WAVE_START = 0;           // 从第几拍开始 dump
    parameter WAVE_END   = 0;        // 第几拍停止 dump 并结束仿真(0 = 不限制)

    // ------------------------- 时钟 / 复位 -------------------------
    reg clock        = 1'b0;
    reg reset        = 1'b1;
    reg io_interrupt = 1'b0;

    always #CLK_HALF clock = ~clock;

    // ------------------------- 待测设计 -------------------------
    ysyx_26040135 dut (
        .clock        (clock),
        .reset        (reset),
        .io_interrupt (io_interrupt),
        .io_master_awready (1'b0),
        .io_master_wready  (1'b0),
        .io_master_bvalid  (1'b0),
        .io_master_bid     ({4{1'b0}}),
        .io_master_bresp   ({2{1'b0}}),
        .io_master_arready (1'b0),
        .io_master_rvalid  (1'b0),
        .io_master_rid     ({4{1'b0}}),
        .io_master_rdata   ({32{1'b0}}),
        .io_master_rresp   ({2{1'b0}}),
        .io_master_rlast   (1'b0),
        .io_slave_awvalid  (1'b0),
        .io_slave_awid     ({4{1'b0}}),
        .io_slave_awaddr   ({32{1'b0}}),
        .io_slave_awlen    ({8{1'b0}}),
        .io_slave_awsize   ({3{1'b0}}),
        .io_slave_awburst  ({2{1'b0}}),
        .io_slave_wvalid   (1'b0),
        .io_slave_wdata    ({32{1'b0}}),
        .io_slave_wstrb    ({4{1'b0}}),
        .io_slave_wlast    (1'b0),
        .io_slave_bready   (1'b0),
        .io_slave_arvalid  (1'b0),
        .io_slave_arid     ({4{1'b0}}),
        .io_slave_araddr   ({32{1'b0}}),
        .io_slave_arlen    ({8{1'b0}}),
        .io_slave_arsize   ({3{1'b0}}),
        .io_slave_arburst  ({2{1'b0}}),
        .io_slave_rready   (1'b0)
    );

    // ------------------------- 装载存储器镜像 -------------------------

    defparam dut.ram.MEM_INIT = 1;
    defparam dut.ram.MEM_FILE = "ram_init.hex";
    defparam dut.u_icache.MEM_INIT = 1;
    defparam dut.u_icache.MEM_FILE = "ram_init.hex";


    integer    cyc      = 0;
    reg [31:0] last_pc  = 32'h0;
    integer    same_cnt = 0;


    // ------------------------- X 检测 -------------------------
    // 只看 pc 和访存地址(IFU 取指地址 / LSU 读地址 / LSU 写地址)
    // 只要其中任何一个 bit 是 X/Z, 立即报错并结束仿真
    parameter X_CHECK = 1;

    always @(posedge clock) begin
        if (!reset && X_CHECK) begin
            if (^{dut.ifu.pc} === 1'bx) begin
                $display("[X] pc             = %b  (c=%0d t=%0t)", dut.ifu.pc, cyc, $time);
                $display("[X] X on pc, finish"); $finish;
            end
            if (dut.ifu.fetch_valid && (^{dut.ifu.fetch_addr} === 1'bx)) begin
                $display("[X] ifu.fetch_addr = %b  (c=%0d t=%0t)", dut.ifu.fetch_addr, cyc, $time);
                $display("[X] X on ifu.fetch_addr, finish"); $finish;
            end
            if (dut.lsu.bus_arvalid && (^{dut.lsu.bus_araddr} === 1'bx)) begin
                $display("[X] lsu.bus_araddr = %b  (c=%0d t=%0t)", dut.lsu.bus_araddr, cyc, $time);
                $display("[X] X on lsu.bus_araddr, finish"); $finish;
            end
            if (dut.lsu.bus_awvalid && (^{dut.lsu.bus_awaddr} === 1'bx)) begin
                $display("[X] lsu.bus_awaddr = %b  (c=%0d t=%0t)", dut.lsu.bus_awaddr, cyc, $time);
                $display("[X] X on lsu.bus_awaddr, finish"); $finish;
            end
        end
    end

    // ------------------------- 运行控制 -------------------------

    initial begin
        if (WAVE_EN) $dumpfile("wave.vcd");          // 先定文件名, 真正 dump 在 WAVE_START 那拍
        $display("[TB] NPC iverilog 仿真开始");
        #100;
        reset = 1'b0;
        $display("[TB] reset 释放, 从 pc = %08x 开始执行", dut.ifu.pc);
        // $display("mem[0..7] = %02x %02x %02x %02x %02x %02x %02x %02x",
        //     dut.ram.mem[0], dut.ram.mem[1], dut.ram.mem[2], dut.ram.mem[3],
        //     dut.ram.mem[4], dut.ram.mem[5], dut.ram.mem[6], dut.ram.mem[7]);
    end

    always @(posedge clock) begin
        if (!reset) begin

            // ---- 波形窗口控制 ----
            if (WAVE_EN && cyc == WAVE_START) begin
                // 只 dump CPU 侧, 不 dump ram 的 mem[](1MB 字节数组会把 VCD 撑爆)
                $dumpvars(1, top);              // TB: clock/reset
                $dumpvars(1, top.dut);          // CPU 顶层 wire(bus_* 等)
                $dumpvars(1, top.dut.ifu);
                $dumpvars(1, top.dut.idu);
                $dumpvars(1, top.dut.exu);
                $dumpvars(1, top.dut.lsu);
                $dumpvars(1, top.dut.wbu);
                $dumpvars(1, top.dut.u_icache);
                $dumpvars(1, top.dut.u_xbar);
                $dumpvars(1, top.dut.u_clint);
                $dumpvars(1, top.dut.GPR);
                // RAM: 只要控制/握手信号, 不要 mem[]
                $dumpvars(0, top.dut.ram.rstate);
                $dumpvars(0, top.dut.ram.bus_arready);
                $dumpvars(0, top.dut.ram.bus_rvalid);
                $dumpvars(0, top.dut.ram.bus_rlast);
                $dumpvars(0, top.dut.ram.bus_awready);
                $dumpvars(0, top.dut.ram.bus_wready);
                $dumpvars(0, top.dut.ram.bus_bvalid);
                $display("[TB] 开始 dump 波形 (cyc=%0d)", cyc);
            end

            if(WAVE_EN) begin
                $dumpflush;
            end

            if (WAVE_EN && WAVE_END != 0 && cyc == WAVE_END) begin
                $dumpoff;
                $dumpflush;
                $display("[TB] 到达 WAVE_END=%0d, 停止 dump 并结束仿真", WAVE_END);
                $finish;
            end

            // ------------------------- 结束条件: ebreak -------------------------
            // AM 的 halt() 是 ebreak, 执行到它就意味着程序结束
            if (dut.exu.ebreak_save) begin
                $display("[TB] 执行到 ebreak, 结束仿真");
                $display("[TB]   pc   = %08x", dut.ifu.pc);
                $display("[TB]   a0   = %08x  (0 = 程序返回 0)", dut.GPR.gpr[10]);
                $display("[TB]   cyc  = %0d", cyc);
                if (WAVE_EN) begin $dumpoff; $dumpflush; end
                $finish;
            end

            cyc <= cyc + 1;
            // $display("[TB] cyc=%0d  pc=%08x  instr=%08x", cyc, dut.ifu.pc, dut.ifu.out_instr);

        end
    end

endmodule

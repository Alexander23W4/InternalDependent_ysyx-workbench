
`timescale 1ns/1ns

module top;

    parameter MAX_CYC   = 2000000;      // 超时拍数
    parameter TRACE_N   = 50;           // 前 N 条 pc 打印出来
    parameter STUCK_CYC = 500;          // pc 连续不变多少拍认为程序结束
    parameter DEBUG_CYC = 0;            // >0: 前 N 拍打印握手链，排查卡死用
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
        .io_interrupt (io_interrupt)
    );

    // ------------------------- 装载存储器镜像 -------------------------

    defparam dut.ram.MEM_INIT = 1;
    defparam dut.ram.MEM_FILE = "ram_init.hex";


    integer    cyc      = 0;
    reg [31:0] last_pc  = 32'h0;
    integer    same_cnt = 0;

    // ------------------------- 握手链调试打印 -------------------------
    // DEBUG_CYC > 0 时，前 DEBUG_CYC 拍把 IFU / icache / xbar / RAM 的握手状态打出来
    always @(posedge clock) begin
        if (!reset && DEBUG_CYC > 0 && cyc < DEBUG_CYC) begin
            $display("cyc=%0d pc=%08x | ifu: st=%0d fv=%b cbi=%b ivid=%b | icache: st=%0d fv=%b arv=%b arr=%b rv=%b rl=%b rr=%b | xbar: st=%0d | ram: st=%0d m_arv=%b m_arr=%b | exu.in_ready=%b idu.in_ready=%b",
                     cyc, dut.ifu.pc,
                     dut.ifu.state, dut.ifu.fetch_valid, dut.ifu.cbi, dut.ifu.instr_valid,
                     dut.u_icache.state, dut.u_icache.fetch_valid,
                     dut.bus_icache_arvalid, dut.bus_icache_arready,
                     dut.bus_icache_rvalid, dut.bus_icache_rlast, dut.bus_icache_rready,
                     dut.u_xbar.state,
                     dut.ram.rstate, dut.bus_master_arvalid, dut.bus_master_arready,
                     dut.exu.in_ready, dut.idu.in_ready);
        end
    end

    // ------------------------- 运行控制 -------------------------

    initial begin
        if (WAVE_EN) $dumpfile("wave.vcd");          // 先定文件名, 真正 dump 在 WAVE_START 那拍
        $display("[TB] NPC iverilog 仿真开始");
        #100;
        reset = 1'b0;
        $display("[TB] reset 释放, 从 pc = %08x 开始执行", dut.ifu.pc);
        $display("mem[0..7] = %02x %02x %02x %02x %02x %02x %02x %02x",
            dut.ram.mem[0], dut.ram.mem[1], dut.ram.mem[2], dut.ram.mem[3],
            dut.ram.mem[4], dut.ram.mem[5], dut.ram.mem[6], dut.ram.mem[7]);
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
                $dumpvars(0, top.dut.ram.wstate);
                $dumpvars(0, top.dut.ram.bus_arready);
                $dumpvars(0, top.dut.ram.bus_rvalid);
                $dumpvars(0, top.dut.ram.bus_rlast);
                $dumpvars(0, top.dut.ram.bus_awready);
                $dumpvars(0, top.dut.ram.bus_wready);
                $dumpvars(0, top.dut.ram.bus_bvalid);
                $display("[TB] 开始 dump 波形 (cyc=%0d)", cyc);
            end
            if (WAVE_EN && WAVE_END != 0 && cyc == WAVE_END) begin
                $dumpoff;
                $dumpflush;
                $display("[TB] 到达 WAVE_END=%0d, 停止 dump 并结束仿真", WAVE_END);
                $finish;
            end

            cyc <= cyc + 1;
            $display("[TB] cyc=%0d  pc=%08x  instr=%08x", cyc, dut.ifu.pc, dut.ifu.out_instr);



            // pc 变化: 打印前 TRACE_N 条, 并清"卡住"计数
            if (dut.ifu.pc !== last_pc) begin
                last_pc  <= dut.ifu.pc;
                same_cnt <= 0;
                if (cyc < TRACE_N)
                    $display("[TB] cyc=%0d  pc=%08x  instr=%08x", cyc, dut.ifu.pc, dut.ifu.out_instr);
            end else begin
                same_cnt <= same_cnt + 1;
            end

            // pc 长时间不动 -> 认为程序结束（halt 是 ebreak + while(1)）
            if (same_cnt == STUCK_CYC) begin
                $display("[TB] pc 连续 %0d 拍不变 (pc=%08x), 认为程序结束", STUCK_CYC, dut.ifu.pc);
                $display("[TB] a0 = %08x  mcause = %0d  mepc = %08x  mtvec = %08x",
                         dut.GPR.gpr[10], dut.exu.mcause, dut.exu.mepc, dut.exu.mtvec);
                $display("[TB] 总周期 = %0d", cyc);
                $finish;
            end

            // 超时
            if (cyc >= MAX_CYC) begin
                $display("[TB] TIMEOUT: 跑了 %0d 拍", cyc);
                $display("[TB] pc = %08x  a0 = %08x  mcause = %0d",
                         dut.ifu.pc, dut.GPR.gpr[10], dut.exu.mcause);
                $finish;
            end
        end
    end

endmodule

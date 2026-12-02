/* ==================== vsrc/ysyx_26040135.v ==================== */
/* verilator lint_off UNUSEDSIGNAL */

/*
写verilog / SV之前, 要画好硬件框图: 组合逻辑块  寄存器  IP核  连线

硬件描述部分: 变量定义(wire reg logic)   连线   时序逻辑块  组合逻辑和组合逻辑块

UVM部分

// ⭐  打⭐标注的都是cpu的 流控制 信号, 流控制信号固定使用寄存器, 用时序逻辑赋值
*/

/*
SRAM	              0x0f00_0000~0x0fff_ffff     0x0f000000~0x0f001fff (8KB)
MROM	              0x2000_0000~0x2000_0fff

UART16550	          0x1000_0000~0x1000_0fff

Flash	              0x3000_0000~0x3fff_ffff     0x3000_0000 ~ 0x30ff_ffff (16MB)
SPI master	          0x1000_1000~0x1000_1fff

PSRAM	              0x8000_0000~0x9fff_ffff
SDRAM	              0xa000_0000~0xbfff_ffff

GPIO	              0x1000_2000~0x1000_200f

CLINT	              0x0200_0000~0x0200_ffff

PS2	                  0x1001_1000~0x1001_1007
VGA	                  0x2100_0000~0x211f_ffff
ChipLink MMIO	      0x4000_0000~0x7fff_ffff
ChipLink MEM	      0xc000_0000~0xffff_ffff




⭐: 实现流水线处理器

先把npc拆成5级流水, 中间加握手信号     IF | ID | EX | LS | (EX2)WB

流水线存在以下三种冒险, 为了避免冒险, 就会造成阻塞, 降低流水线的效率

结构冒险: 寄存器读只有 EX 用, 寄存器写只有 WB 用, 不会冲突
        存储器, IF 和 LS 的同时访问读通道会有结构冒险, Xbar采用IFU优先 (至于更复杂的调度策略先留着)

数据冒险: RAW 
    寄存器RAW[WB]: 存下还没写的寄存器, 每次读寄存器都遍历, 如果有还没写完(发生RAW)就阻塞  (只要把 in.ready 和 out.valid 置为无效即可)

    存储器RAW: 现在只有EX会写, 而且暂时不考虑自修改代码, 先默认 IF 不会 fetch 的指令是不会被修改的, 不存在存储器 RAW

控制冒险:
    选择最简单的分支预测

    冲刷操作:
    -> 清理控制信号                例如, 通过将valid置为无效, 可以将大部分部件正在执行的指令直接冲刷掉.
    -> 等待并消除影响控制信号的因素
    -> 确认推测正确后再更新状态量        寄存器堆, 更新CSR, 写内存, 访问外设


⭐:
流水线的目的就是为了降低P
为了降低C, 必须要拆分长组合路径, 在中间加reg

流水线的性能瓶颈就是在于  两种指令: 访存 和 跳转 
    io前后依赖带来的强制串行 & ram的有限带宽和处理速度慢    
    访存问题带来的阻塞, 具体表现为IFU & LSU 阻塞其他级, 使得其他级空闲, 没有充分工作来降低P

    跳转的问题就是分支预测带来的flush时间

我能想到的解决方案有:
-> 优化分支预测算法
静态分支预测     dsa核可以根据应用场景的统计规律设置统计上最优的分支预测算法
动态分支预测

-> 减少访存时间:
减少访存  
分散访存(不要连续访存)[编译器]   
使用cache

-> 不要让访存阻塞其他级
旁路bypass     现在已经实现
乱序多发射      如果一个指令因为各种原因被阻塞(io依赖, 访存..), 那么先进行后面的指令   (乱序可以尝试下, 多发射需要多个功能部件, 面积不允许)
尽可能把存在io依赖的多个指令放得最开[编译器]

*/

/*
先明确流片的面积和时序要求    23000(25000)um2   
    [yzh的参考设计在添加icache后面积为22730, 同时频率可以达到1081MHz, 运行microbench显示的Total time为4.49s.]


B5现阶段实际优化方案:

⭐ Cache:
    替换算法, block, set, set-associative, 大小, 预取


⭐(必须实现) 错误处理, 比如bresp != 2'b00, 怎么处理    (纯硬件)  
这个讲义里面要求实现了, 要是通过修改mret到当前阶段pc, 并且修改mcause来实现, 并对现有残余进行冲刷.

指令可能会在推测执行时抛出异常, 但如果推测错误, 那实际上这条指令不应该被执行, 所抛出的异常也不应该被处理. 
现在推测执行只有可能是IFU, IFU对应的异常有0和1
如果IFU握手提交了这个instr, 那么这个instr肯定是有效的, 这时如果他出现exception, 再报错

因此, 在异常处理过程中需要更新处理器状态的操作, 都需要等到确认推测正确后, 才能真正进行, 包括写入mepc, mcause, 跳转到mtvec所指示的位置等.

当下实现这些:
异常号	异常描述	最早产生的部件
0	Instruction address misaligned	IFU    @
1	Instruction access fault	IFU      @
2	Illegal Instruction	IDU   @
4	Load address misaligned	LSU
5	Load access fault	LSU
6	Store/AMO address misaligned	LSU
7	Store/AMO access fault	LSU
11	Environment call from M-mode	IDU  @



*/

/*
⭐ B阶段考核准备:

弄完最后一点点PPA优化, 还有exception handler
ebreak 怎么处理呢

做完讲义B-extra内容, 满足流片需求

熟读B阶段所有代码

强化debug工具


⭐ 后续:
研究rocketchip的设计框图和rtl

阅读计算的本质, 重新精读ysyx代码和riscv开放架构设计之道, 重点注意gcc-flag, 每个flag对IPC的作用
*/

module ysyx_26040135(
    
    // ⭐: 现在cpu的引脚已经完全符合要求
    input clock,
    input reset,
    input io_interrupt,   //

    // 这种 普通的port 不能直接连到 interface modport, 应该先练到通用的interface port, 再连到 modport
    output        io_master_awvalid,   
    input         io_master_awready,
    output [3:0]  io_master_awid,
    output [31:0] io_master_awaddr,
    output [7:0]  io_master_awlen,
    output [2:0]  io_master_awsize,
    output [1:0]  io_master_awburst,

    output        io_master_wvalid,
    input         io_master_wready,
    output [31:0] io_master_wdata,
    output [3:0]  io_master_wstrb,
    output        io_master_wlast,

    input         io_master_bvalid,
    output        io_master_bready,
    input  [3:0]  io_master_bid,
    input  [1:0]  io_master_bresp,

    output        io_master_arvalid,
    input         io_master_arready,
    output [3:0]  io_master_arid,
    output [31:0] io_master_araddr,
    output [7:0]  io_master_arlen,
    output [2:0]  io_master_arsize,
    output [1:0]  io_master_arburst,

    input         io_master_rvalid,
    output        io_master_rready,
    input  [3:0]  io_master_rid,
    input  [31:0] io_master_rdata,
    input  [1:0]  io_master_rresp,
    input         io_master_rlast,

    input         io_slave_awvalid,
    output        io_slave_awready,
    input  [3:0]  io_slave_awid,
    input  [31:0] io_slave_awaddr,
    input  [7:0]  io_slave_awlen,
    input  [2:0]  io_slave_awsize,
    input  [1:0]  io_slave_awburst,

    input         io_slave_wvalid,
    output        io_slave_wready,
    input  [31:0] io_slave_wdata,
    input  [3:0]  io_slave_wstrb,
    input         io_slave_wlast,

    output        io_slave_bvalid,
    input         io_slave_bready,
    output [3:0]  io_slave_bid,
    output [1:0]  io_slave_bresp,

    input         io_slave_arvalid,
    output        io_slave_arready,
    input  [3:0]  io_slave_arid,
    input  [31:0] io_slave_araddr,
    input  [7:0]  io_slave_arlen,
    input  [2:0]  io_slave_arsize,
    input  [1:0]  io_slave_arburst,

    output        io_slave_rvalid,
    input         io_slave_rready,
    output [3:0]  io_slave_rid,
    output [31:0] io_slave_rdata,
    output [1:0]  io_slave_rresp,
    output        io_slave_rlast

);


// 引出到verilator顶层的信号写在这里
    wire [32*16-1:0] dbg_reg;   
    wire [31:0] _mstatus, _mepc, _mcause, _mtvec, _mcycle, _mcycleh, _mvendorid, _marchid; 
    wire [31:0] _pc;
    wire [31:0] _instr;
    
    wire _new_instr;

    wire __ebreak_end;
    wire _wen;   // 用于确定difftest时机
    wire [31:0] _wbu_pc;

    assign _wen = wen;
    assign _wbu_pc = wbu_pc_out;

    wire _ifu_out_valid;
    wire _exu_in_ready;
    wire _exu_out_valid;
    wire _lsu_in_ready;
    wire _lsu_out_valid;
    wire _wbu_in_ready;

    assign _ifu_out_valid = valid_fd;
    assign _exu_in_ready = ready_de;
    assign _exu_out_valid = valid_el;
    assign _lsu_in_ready = ready_el;
    assign _lsu_out_valid = valid_lw;
    assign _wbu_in_ready = ready_lw;

/*------------------------------------------------------------------------------------------------------------
XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX
-------------------------------------------------------------------------------------------------------------*/

// 流水线级间连接

    ysyx_26040135_AXI_ICACHE icache (
        .mbus_araddr(bus_icache_araddr),
        .mbus_arvalid(bus_icache_arvalid),
        .mbus_arready(bus_icache_arready),
        .mbus_arid(bus_icache_arid),
        .mbus_arlen(bus_icache_arlen),
        .mbus_arburst(bus_icache_arburst),
        .mbus_arsize(bus_icache_arsize),
        .mbus_rdata(bus_icache_rdata),
        .mbus_rresp(bus_icache_rresp),
        .mbus_rvalid(bus_icache_rvalid),
        .mbus_rready(bus_icache_rready),
        .mbus_rid(bus_icache_rid),
        .mbus_rlast(bus_icache_rlast),
        .mbus_awaddr(bus_icache_awaddr),
        .mbus_awvalid(bus_icache_awvalid),
        .mbus_awready(bus_icache_awready),
        .mbus_awsize(bus_icache_awsize),
        .mbus_awid(bus_icache_awid),
        .mbus_awlen(bus_icache_awlen),
        .mbus_awburst(bus_icache_awburst),
        .mbus_wdata(bus_icache_wdata),
        .mbus_wstrb(bus_icache_wstrb),
        .mbus_wvalid(bus_icache_wvalid),
        .mbus_wready(bus_icache_wready),
        .mbus_wlast(bus_icache_wlast),
        .mbus_bresp(bus_icache_bresp),
        .mbus_bvalid(bus_icache_bvalid),
        .mbus_bready(bus_icache_bready),
        .mbus_bid(bus_icache_bid),
        .clock(clock),
        .reset(reset),

        .fetch_valid(fetch_valid),
        .instr_valid(instr_valid),
        .instr(instr_icache),
        .fetch_error(fetch_error),
        .fetch_addr(fetch_addr),

        .icache_flush(icache_flush)
    );

    wire fetch_valid;
    wire instr_valid;
    wire [31:0] instr_icache;
    wire [1:0] fetch_error;
    wire [31:0] fetch_addr;
    wire icache_flush;

    ysyx_26040135_AXI_IFU ifu (
        .clock(clock),
        .reset(reset),

        .fetch_valid(fetch_valid),
        .instr_valid(instr_valid),
        .instr(instr_icache),
        .fetch_error(fetch_error),
        .fetch_addr(fetch_addr),

        .out_instr(instr),
        .out_valid(valid_fd),
        .out_ready(ready_rd),
        .out_pc(pc),

        .flush(flush),
        .pc_flush(pc_flush),
        .cbi(compulsory_branch_instrs),

        .bt_valid(bt_valid),
        .b_pc(b_pc),
        .b_target(b_target),
        .taken(taken),

        .exception_0(ifu_exception_0),
        .exception_1(ifu_exception_1)
    ); 

    wire bt_valid;
    wire [31:0] b_pc;
    wire [31:0] b_target;
    wire taken;

    wire ifu_exception_0, ifu_exception_1;

    wire flush;  
    wire [31:0] pc_flush;
    wire [31:0] pc;
    wire [31:0] instr;
    wire valid_fd;
    wire ready_rd;

    wire compulsory_branch_instrs = jalr | jal | ecall | mret | ebreak | fence_i;

    ysyx_26040135_IDU idu (
        .in_pc(pc), .in_instr(instr), .in_valid(valid_fd), .in_ready(ready_rd),
        .out_valid(valid_de), .out_ready(ready_de), .out_pc(pc_d),

        .addi(addi), .slti(slti), .sltiu(sltiu), .xori(xori), .ori(ori), .andi(andi), .slli(slli), .srli(srli), .srai(srai),
        .add(add), .sub(sub), .sll(sll), .slt(slt), .sltu(sltu), .xor_inst(xor_inst), .srl(srl), .sra(sra), .or_inst(or_inst), .and_inst(and_inst),
        .lb(lb), .lh(lh), .lw(lw), .lbu(lbu), .lhu(lhu), .sb(sb), .sh(sh), .sw(sw),
        .beq(beq), .bne(bne), .blt(blt), .bge(bge), .bltu(bltu), .bgeu(bgeu),
        .jal(jal), .jalr(jalr),
        .lui(lui), .auipc(auipc),
        .ebreak(ebreak), .ecall(ecall),
        .csrrw(csrrw), .csrrs(csrrs), .csrrc(csrrc), .mret(mret),
        .fence_i(fence_i),
        
        .rd(rd), .rs1(rs1), .rs2(rs2), .imm(imm),

        .out_instr(instr_de),
        .taken(taken),
        .taken_out(taken_de),

        .ifu_exception_0(ifu_exception_0),
        .ifu_exception_1(ifu_exception_1),

        .exception_0(exception_0),
        .exception_1(exception_1),
        .exception_2(exception_2)
    );

    wire valid_de, ready_de;
    wire [31:0] pc_d;
    wire addi, slti, sltiu, xori, ori, andi, slli, srli, srai;
    wire add, sub, sll, slt, sltu, xor_inst, srl, sra, or_inst, and_inst;
    wire lb, lh, lw, lbu, lhu, sb, sh, sw;
    wire beq, bne, blt, bge, bltu, bgeu;
    wire jal, jalr;
    wire lui, auipc;
    wire ebreak, ecall, csrrw, csrrs, csrrc, mret, fence_i;
    wire exception_0, exception_1, exception_2;

    wire [4:0] rd, rs1, rs2;
    wire [31:0] imm;
    wire [31:0] instr_de;
    wire taken_de;


ysyx_26040135_EXU exu (
    .clock(clock), .reset(reset), .pc(pc_d), .instr(instr_de),
    .rdata1(rdata1), .rdata2(rdata2), .imm(imm),

    .add(add), .addi(addi), .sub(sub), .lui(lui), .auipc(auipc),
    .and_inst(and_inst), .or_inst(or_inst), .xor_inst(xor_inst),
    .andi(andi), .ori(ori), .xori(xori),
    .sll(sll), .srl(srl), .sra(sra), .slli(slli), .srli(srli), .srai(srai),
    .slt(slt), .sltu(sltu), .slti(slti), .sltiu(sltiu),
    .jal(jal), .jalr(jalr),
    .lb(lb), .lh(lh), .lw(lw), .lbu(lbu), .lhu(lhu),
    .sb(sb), .sh(sh), .sw(sw),
    .beq(beq), .bne(bne), .blt(blt), .bge(bge), .bltu(bltu), .bgeu(bgeu),
    .ebreak(ebreak), .ecall(ecall), .mret(mret), .fence_i(fence_i),
    .csrrw(csrrw), .csrrs(csrrs), .csrrc(csrrc),

    .exception_0(exception_0), .exception_1(exception_1), .exception_2(exception_2),

    .rd(rd), .rs1(rs1), .rs2(rs2),

    .wen(wen), .rd_wb(rd_wbu),

    ._mstatus(_mstatus), ._mtvec(_mtvec), ._mepc(_mepc), ._mcause(_mcause),
    ._mcycle(_mcycle), ._mcycleh(_mcycleh),
    ._mvendorid(_mvendorid), ._marchid(_marchid),
    ._pc(_pc), ._instr(_instr), ._new_instr(_new_instr),

    .in_valid(valid_de), .in_ready(ready_de),
    .out_valid(valid_el),
    .out_ready(ready_el),

    .is_ls(is_ls),
    .io(io), .io_type(io_type), .read_is_u(read_is_u),
    .rd_out(rd_out), .lsu_wdata(lsu_wdata), .lsu_addr(lsu_addr), .ic_wb_wdata(ic_wb_wdata), 

    .rs1_out(rs1_out), .rs2_out(rs2_out),

    .flush(flush), .pc_flush(pc_flush),

    .ebreak_end(__ebreak_end),

    .ren(ren),

    .bt_valid(bt_valid),
    .b_pc(b_pc),
    .b_target(b_target),
    .taken(taken_de),

    .icache_flush(icache_flush)
);
    wire is_ls;
    wire ren;


    ysyx_26040135_dbg_register GPR(
        .clock(clock),
        .reset(reset),
        .wen(wen), // WB
        .ren(ren),
        .raddr1(rs1_out),  // EX
        .raddr2(rs2_out), // EX
        .waddr(rd_wbu), // WB
        .wdata(wdata_wbu), // WB

        .rdata1(rdata1),  // EX
        .rdata2(rdata2),  // EX
        .dbg_regs(dbg_reg)
    );

    wire valid_el;
    wire ready_el;
    wire io;
    wire [1:0] io_type;
    wire read_is_u;
    wire [4:0] rd_out, rs1_out, rs2_out;
    wire [31:0] lsu_wdata, lsu_addr, ic_wb_wdata;
    wire [31:0] rdata1, rdata2;


    ysyx_26040135_AXI_LSU lsu (
        .bus_araddr(bus_lsu_araddr),
        .bus_arvalid(bus_lsu_arvalid),
        .bus_arready(bus_lsu_arready),
        .bus_arid(bus_lsu_arid),
        .bus_arlen(bus_lsu_arlen),
        .bus_arburst(bus_lsu_arburst),
        .bus_arsize(bus_lsu_arsize),
        .bus_rdata(bus_lsu_rdata),
        .bus_rresp(bus_lsu_rresp),
        .bus_rvalid(bus_lsu_rvalid),
        .bus_rready(bus_lsu_rready),
        .bus_rid(bus_lsu_rid),
        .bus_rlast(bus_lsu_rlast),
        .bus_awaddr(bus_lsu_awaddr),
        .bus_awvalid(bus_lsu_awvalid),
        .bus_awready(bus_lsu_awready),
        .bus_awsize(bus_lsu_awsize),
        .bus_awid(bus_lsu_awid),
        .bus_awlen(bus_lsu_awlen),
        .bus_awburst(bus_lsu_awburst),
        .bus_wdata(bus_lsu_wdata),
        .bus_wstrb(bus_lsu_wstrb),
        .bus_wvalid(bus_lsu_wvalid),
        .bus_wready(bus_lsu_wready),
        .bus_wlast(bus_lsu_wlast),
        .bus_bresp(bus_lsu_bresp),
        .bus_bvalid(bus_lsu_bvalid),
        .bus_bready(bus_lsu_bready),
        .bus_bid(bus_lsu_bid),
        .clock(clock),
        .reset(reset),

        .is_ls(is_ls),
        .io(io),
        .io_type(io_type),
        .read_is_u(read_is_u),
        .rd(rd_out),
        .lsu_wdata(lsu_wdata),
        .lsu_addr(lsu_addr),
        .ic_wb_wdata(ic_wb_wdata),
        .pc_in(_pc),

        .in_valid(valid_el),
        .in_ready(ready_el),
        .out_valid(valid_lw),
        .out_ready(ready_lw),

        .wdata(wdata_lw),
        .rd_out(rd_lsu),
        .pc_out(lsu_pc_out)
    );

    wire valid_lw, ready_lw;
    wire [31:0] wdata_lw;
    wire [4:0] rd_lsu;
    wire [31:0] lsu_pc_out;


    ysyx_26040135_WBU wbu (
        .clock(clock),
        .reset(reset),

        .in_valid(valid_lw),
        .in_ready(ready_lw),

        .rd(rd_lsu),
        .wdata(wdata_lw),
        .pc_in(lsu_pc_out),

        .wen(wen),
        .rd_wb(rd_wbu),
        .wdata_wb(wdata_wbu),
        .pc_out(wbu_pc_out)
    );

    wire wen;
    wire [4:0] rd_wbu;
    wire [31:0] wdata_wbu;
    wire [31:0] wbu_pc_out;


/*------------------------------------------------------------------------------------------------------------
XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX
-------------------------------------------------------------------------------------------------------------*/

// ⭐: BUS 总线相关
    wire [31:0] bus_lsu_araddr;
    wire bus_lsu_arvalid;
    wire bus_lsu_arready;
    wire [3:0] bus_lsu_arid;
    wire [7:0] bus_lsu_arlen;
    wire [1:0] bus_lsu_arburst;
    wire [2:0] bus_lsu_arsize;
    wire [31:0] bus_lsu_rdata;
    wire [1:0] bus_lsu_rresp;
    wire bus_lsu_rvalid;
    wire bus_lsu_rready;
    wire [3:0] bus_lsu_rid;
    wire bus_lsu_rlast;
    wire [31:0] bus_lsu_awaddr;
    wire bus_lsu_awvalid;
    wire bus_lsu_awready;
    wire [2:0] bus_lsu_awsize;
    wire [3:0] bus_lsu_awid;
    wire [7:0] bus_lsu_awlen;
    wire [1:0] bus_lsu_awburst;
    wire [31:0] bus_lsu_wdata;
    wire [3:0] bus_lsu_wstrb;
    wire bus_lsu_wvalid;
    wire bus_lsu_wready;
    wire bus_lsu_wlast;
    wire [1:0] bus_lsu_bresp;
    wire bus_lsu_bvalid;
    wire bus_lsu_bready;
    wire [3:0] bus_lsu_bid;
    wire [31:0] bus_master_araddr;
    wire bus_master_arvalid;
    wire bus_master_arready;
    wire [3:0] bus_master_arid;
    wire [7:0] bus_master_arlen;
    wire [1:0] bus_master_arburst;
    wire [2:0] bus_master_arsize;
    wire [31:0] bus_master_rdata;
    wire [1:0] bus_master_rresp;
    wire bus_master_rvalid;
    wire bus_master_rready;
    wire [3:0] bus_master_rid;
    wire bus_master_rlast;
    wire [31:0] bus_master_awaddr;
    wire bus_master_awvalid;
    wire bus_master_awready;
    wire [2:0] bus_master_awsize;
    wire [3:0] bus_master_awid;
    wire [7:0] bus_master_awlen;
    wire [1:0] bus_master_awburst;
    wire [31:0] bus_master_wdata;
    wire [3:0] bus_master_wstrb;
    wire bus_master_wvalid;
    wire bus_master_wready;
    wire bus_master_wlast;
    wire [1:0] bus_master_bresp;
    wire bus_master_bvalid;
    wire bus_master_bready;
    wire [3:0] bus_master_bid;
    wire [31:0] bus_clint_araddr;
    wire bus_clint_arvalid;
    wire bus_clint_arready;
    wire [3:0] bus_clint_arid;
    wire [7:0] bus_clint_arlen;
    wire [1:0] bus_clint_arburst;
    wire [2:0] bus_clint_arsize;
    wire [31:0] bus_clint_rdata;
    wire [1:0] bus_clint_rresp;
    wire bus_clint_rvalid;
    wire bus_clint_rready;
    wire [3:0] bus_clint_rid;
    wire bus_clint_rlast;
    wire [31:0] bus_clint_awaddr;
    wire bus_clint_awvalid;
    wire bus_clint_awready;
    wire [2:0] bus_clint_awsize;
    wire [3:0] bus_clint_awid;
    wire [7:0] bus_clint_awlen;
    wire [1:0] bus_clint_awburst;
    wire [31:0] bus_clint_wdata;
    wire [3:0] bus_clint_wstrb;
    wire bus_clint_wvalid;
    wire bus_clint_wready;
    wire bus_clint_wlast;
    wire [1:0] bus_clint_bresp;
    wire bus_clint_bvalid;
    wire bus_clint_bready;
    wire [3:0] bus_clint_bid;
    wire [31:0] bus_icache_araddr;
    wire bus_icache_arvalid;
    wire bus_icache_arready;
    wire [3:0] bus_icache_arid;
    wire [7:0] bus_icache_arlen;
    wire [1:0] bus_icache_arburst;
    wire [2:0] bus_icache_arsize;
    wire [31:0] bus_icache_rdata;
    wire [1:0] bus_icache_rresp;
    wire bus_icache_rvalid;
    wire bus_icache_rready;
    wire [3:0] bus_icache_rid;
    wire bus_icache_rlast;
    wire [31:0] bus_icache_awaddr;
    wire bus_icache_awvalid;
    wire bus_icache_awready;
    wire [2:0] bus_icache_awsize;
    wire [3:0] bus_icache_awid;
    wire [7:0] bus_icache_awlen;
    wire [1:0] bus_icache_awburst;
    wire [31:0] bus_icache_wdata;
    wire [3:0] bus_icache_wstrb;
    wire bus_icache_wvalid;
    wire bus_icache_wready;
    wire bus_icache_wlast;
    wire [1:0] bus_icache_bresp;
    wire bus_icache_bvalid;
    wire bus_icache_bready;
    wire [3:0] bus_icache_bid;

    assign io_master_awvalid = bus_master_awvalid;
    assign io_master_awid    = bus_master_awid;
    assign io_master_awaddr  = bus_master_awaddr;
    assign io_master_awlen   = bus_master_awlen;
    assign io_master_awsize  = bus_master_awsize;
    assign io_master_awburst = bus_master_awburst;

    assign bus_master_awready = io_master_awready;
    assign io_master_wvalid = bus_master_wvalid;
    assign io_master_wdata  = bus_master_wdata;
    assign io_master_wstrb  = bus_master_wstrb;
    assign io_master_wlast  = bus_master_wlast;


    assign bus_master_wready = io_master_wready;
    assign bus_master_bvalid = io_master_bvalid;
    assign bus_master_bid    = io_master_bid;
    assign bus_master_bresp  = io_master_bresp;


    assign io_master_bready = bus_master_bready;
    assign io_master_arvalid = bus_master_arvalid;
    assign io_master_arid    = bus_master_arid;
    assign io_master_araddr  = bus_master_araddr;
    assign io_master_arlen   = bus_master_arlen;
    assign io_master_arsize  = bus_master_arsize;
    assign io_master_arburst = bus_master_arburst;

    assign bus_master_arready = io_master_arready;
    assign bus_master_rvalid = io_master_rvalid;
    assign bus_master_rid    = io_master_rid;
    assign bus_master_rdata  = io_master_rdata;
    assign bus_master_rresp  = io_master_rresp;
    assign bus_master_rlast  = io_master_rlast;
    assign io_master_rready = bus_master_rready;



    ysyx_26040135_AXI4_Xbar u_xbar (
        .clock   (clock),
        .reset   (reset),
        .ifu_s_araddr(bus_icache_araddr),
        .ifu_s_arvalid(bus_icache_arvalid),
        .ifu_s_arready(bus_icache_arready),
        .ifu_s_arid(bus_icache_arid),
        .ifu_s_arlen(bus_icache_arlen),
        .ifu_s_arburst(bus_icache_arburst),
        .ifu_s_arsize(bus_icache_arsize),
        .ifu_s_rdata(bus_icache_rdata),
        .ifu_s_rresp(bus_icache_rresp),
        .ifu_s_rvalid(bus_icache_rvalid),
        .ifu_s_rready(bus_icache_rready),
        .ifu_s_rid(bus_icache_rid),
        .ifu_s_rlast(bus_icache_rlast),
        .ifu_s_awaddr(bus_icache_awaddr),
        .ifu_s_awvalid(bus_icache_awvalid),
        .ifu_s_awready(bus_icache_awready),
        .ifu_s_awsize(bus_icache_awsize),
        .ifu_s_awid(bus_icache_awid),
        .ifu_s_awlen(bus_icache_awlen),
        .ifu_s_awburst(bus_icache_awburst),
        .ifu_s_wdata(bus_icache_wdata),
        .ifu_s_wstrb(bus_icache_wstrb),
        .ifu_s_wvalid(bus_icache_wvalid),
        .ifu_s_wready(bus_icache_wready),
        .ifu_s_wlast(bus_icache_wlast),
        .ifu_s_bresp(bus_icache_bresp),
        .ifu_s_bvalid(bus_icache_bvalid),
        .ifu_s_bready(bus_icache_bready),
        .ifu_s_bid(bus_icache_bid),
        .lsu_s_araddr(bus_lsu_araddr),
        .lsu_s_arvalid(bus_lsu_arvalid),
        .lsu_s_arready(bus_lsu_arready),
        .lsu_s_arid(bus_lsu_arid),
        .lsu_s_arlen(bus_lsu_arlen),
        .lsu_s_arburst(bus_lsu_arburst),
        .lsu_s_arsize(bus_lsu_arsize),
        .lsu_s_rdata(bus_lsu_rdata),
        .lsu_s_rresp(bus_lsu_rresp),
        .lsu_s_rvalid(bus_lsu_rvalid),
        .lsu_s_rready(bus_lsu_rready),
        .lsu_s_rid(bus_lsu_rid),
        .lsu_s_rlast(bus_lsu_rlast),
        .lsu_s_awaddr(bus_lsu_awaddr),
        .lsu_s_awvalid(bus_lsu_awvalid),
        .lsu_s_awready(bus_lsu_awready),
        .lsu_s_awsize(bus_lsu_awsize),
        .lsu_s_awid(bus_lsu_awid),
        .lsu_s_awlen(bus_lsu_awlen),
        .lsu_s_awburst(bus_lsu_awburst),
        .lsu_s_wdata(bus_lsu_wdata),
        .lsu_s_wstrb(bus_lsu_wstrb),
        .lsu_s_wvalid(bus_lsu_wvalid),
        .lsu_s_wready(bus_lsu_wready),
        .lsu_s_wlast(bus_lsu_wlast),
        .lsu_s_bresp(bus_lsu_bresp),
        .lsu_s_bvalid(bus_lsu_bvalid),
        .lsu_s_bready(bus_lsu_bready),
        .lsu_s_bid(bus_lsu_bid),
        .m_m_araddr(bus_master_araddr),
        .m_m_arvalid(bus_master_arvalid),
        .m_m_arready(bus_master_arready),
        .m_m_arid(bus_master_arid),
        .m_m_arlen(bus_master_arlen),
        .m_m_arburst(bus_master_arburst),
        .m_m_arsize(bus_master_arsize),
        .m_m_rdata(bus_master_rdata),
        .m_m_rresp(bus_master_rresp),
        .m_m_rvalid(bus_master_rvalid),
        .m_m_rready(bus_master_rready),
        .m_m_rid(bus_master_rid),
        .m_m_rlast(bus_master_rlast),
        .m_m_awaddr(bus_master_awaddr),
        .m_m_awvalid(bus_master_awvalid),
        .m_m_awready(bus_master_awready),
        .m_m_awsize(bus_master_awsize),
        .m_m_awid(bus_master_awid),
        .m_m_awlen(bus_master_awlen),
        .m_m_awburst(bus_master_awburst),
        .m_m_wdata(bus_master_wdata),
        .m_m_wstrb(bus_master_wstrb),
        .m_m_wvalid(bus_master_wvalid),
        .m_m_wready(bus_master_wready),
        .m_m_wlast(bus_master_wlast),
        .m_m_bresp(bus_master_bresp),
        .m_m_bvalid(bus_master_bvalid),
        .m_m_bready(bus_master_bready),
        .m_m_bid(bus_master_bid),
        .clint_m_araddr(bus_clint_araddr),
        .clint_m_arvalid(bus_clint_arvalid),
        .clint_m_arready(bus_clint_arready),
        .clint_m_arid(bus_clint_arid),
        .clint_m_arlen(bus_clint_arlen),
        .clint_m_arburst(bus_clint_arburst),
        .clint_m_arsize(bus_clint_arsize),
        .clint_m_rdata(bus_clint_rdata),
        .clint_m_rresp(bus_clint_rresp),
        .clint_m_rvalid(bus_clint_rvalid),
        .clint_m_rready(bus_clint_rready),
        .clint_m_rid(bus_clint_rid),
        .clint_m_rlast(bus_clint_rlast),
        .clint_m_awaddr(bus_clint_awaddr),
        .clint_m_awvalid(bus_clint_awvalid),
        .clint_m_awready(bus_clint_awready),
        .clint_m_awsize(bus_clint_awsize),
        .clint_m_awid(bus_clint_awid),
        .clint_m_awlen(bus_clint_awlen),
        .clint_m_awburst(bus_clint_awburst),
        .clint_m_wdata(bus_clint_wdata),
        .clint_m_wstrb(bus_clint_wstrb),
        .clint_m_wvalid(bus_clint_wvalid),
        .clint_m_wready(bus_clint_wready),
        .clint_m_wlast(bus_clint_wlast),
        .clint_m_bresp(bus_clint_bresp),
        .clint_m_bvalid(bus_clint_bvalid),
        .clint_m_bready(bus_clint_bready),
        .clint_m_bid(bus_clint_bid)
    );


ysyx_26040135_AXI_CLINT u_clint (
        .bus_araddr(bus_clint_araddr),
        .bus_arvalid(bus_clint_arvalid),
        .bus_arready(bus_clint_arready),
        .bus_arid(bus_clint_arid),
        .bus_arlen(bus_clint_arlen),
        .bus_arburst(bus_clint_arburst),
        .bus_arsize(bus_clint_arsize),
        .bus_rdata(bus_clint_rdata),
        .bus_rresp(bus_clint_rresp),
        .bus_rvalid(bus_clint_rvalid),
        .bus_rready(bus_clint_rready),
        .bus_rid(bus_clint_rid),
        .bus_rlast(bus_clint_rlast),
        .bus_awaddr(bus_clint_awaddr),
        .bus_awvalid(bus_clint_awvalid),
        .bus_awready(bus_clint_awready),
        .bus_awsize(bus_clint_awsize),
        .bus_awid(bus_clint_awid),
        .bus_awlen(bus_clint_awlen),
        .bus_awburst(bus_clint_awburst),
        .bus_wdata(bus_clint_wdata),
        .bus_wstrb(bus_clint_wstrb),
        .bus_wvalid(bus_clint_wvalid),
        .bus_wready(bus_clint_wready),
        .bus_wlast(bus_clint_wlast),
        .bus_bresp(bus_clint_bresp),
        .bus_bvalid(bus_clint_bvalid),
        .bus_bready(bus_clint_bready),
        .bus_bid(bus_clint_bid),
        .clock (clock),
        .reset (reset)
);

    assign io_slave_awready = 1'b0;
    assign io_slave_wready  = 1'b0;
    assign io_slave_bvalid  = 1'b0;
    assign io_slave_bid     = 4'b0;
    assign io_slave_bresp   = 2'b0;
    assign io_slave_arready = 1'b0;
    assign io_slave_rvalid  = 1'b0;
    assign io_slave_rid     = 4'b0;
    assign io_slave_rdata   = 32'b0;
    assign io_slave_rresp   = 2'b0;
    assign io_slave_rlast   = 1'b0;


    `include "vsrc/dpi-f.sv"

endmodule

/* verilator lint_off UNUSEDSIGNAL */





/* ==================== vsrc/pipeline/_IFU.v ==================== */

/*
-> 设计:
分支预测算法
BTFN(Backward Taken, Forward Not-taken)  认为分支指令更倾向于向上跳, 不倾向于向下跳
*/

module ysyx_26040135_AXI_IFU (

    input clock,
    input reset,

    // icache
    output reg fetch_valid,
    input instr_valid,   // icache固定给一个周期
    input [31:0] instr,
    input [1:0] fetch_error,
    output [31:0] fetch_addr,

    // pipeline
    output reg out_valid,           
    input out_ready, 

    output reg [31:0] out_instr,    
    output reg [31:0] out_pc,   

    // flush (including exception)
    input flush,
    input [31:0] pc_flush,

    input cbi,

    // branch prediction
    input bt_valid,
    input [31:0] b_pc,
    input [31:0] b_target,

    output reg taken,

    // exception pass
    output reg exception_0,
    output reg exception_1
);

    // BTB +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-

    reg [31:0] btb_pc [1:0];
    reg [31:0] btb_target [1:0];
    reg [1:0] valid;

    always @(posedge clock or posedge reset) begin
        if(reset) begin
            valid <= 2'b00;
        end else begin
            if(bt_valid) begin
                btb_pc[b_pc[2]] <= b_pc;
                btb_target[b_pc[2]] <= b_target;
                valid[b_pc[2]] <= 1'b1;
            end
        end
    end

    // BTB +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-

    // 外部控制信号与返回外部的信号:
    reg _btb_hit;


    // 内部寄存器
    reg [31:0] pc;       
    assign fetch_addr = pc;

    reg flush_save;
    reg [31:0] pc_flush_save;

    wire _flush;
    reg  _fetch_done;    // 代表IFU 完成了一次fetch
    reg  _flush_ifu_blk;
    reg  _flush_ifu_blk_flg;

    assign _flush = flush;



    // 状态
    typedef enum logic [1:0]{ 
        IDLE, FETCH
    } state_t;
    state_t state, next;



// 状态 及 反馈信号 更新
    always @(posedge clock or posedge reset) begin
        if(reset) begin
            state <= IDLE;
            pc <= 32'h30000000;

            out_instr <= '0;
            out_valid <= 1'b0;  

            flush_save <= 1'b0;

        end else begin

            state <= next;             

        // --------------- 以下都是flush的逻辑, 覆盖flush信号在IFU状态机的不同时刻到来的所有情况:

            if(state == FETCH && !instr_valid) begin  // flush_save 是给正在访存, 不能及时冲刷准备的
                if(flush) begin
                    flush_save <= 1'b1;
                    pc_flush_save <= pc_flush;
                end
            end


            if(out_valid && (flush | out_ready)) begin   // ⭐: 这里利用exu的逻辑, flush和out_ready是不会一起来的
                out_valid <= 1'b0;
            end


            if(state == IDLE) begin  // 如果都到IDLE了, 不可能还存有flush_save, 直接监视flush即可
                if(flush) begin
                    pc <= pc_flush;
                end
            end

            if(instr_valid) begin   

                // 要flush的, 在这里先把该清的flag都清理掉
                flush_save <= 1'b0;

                // 这里按照优先级置pc, exception优先.  (按理来说应该越深的指令优先级越高)

                if(flush_save) begin
                    pc <= pc_flush_save;
                end
                else if(flush) begin
                    pc <= pc_flush;
                end 
                else begin 
                    // 更新pc   如果这条没有触发意外, 则正常更新pc, 分为default(+4) 和 触发b-type的分支预测
                    if(pc == btb_pc[pc[2]] && valid[pc[2]] && pc > btb_target[pc[2]]) begin   // BT
                        pc <= btb_target[pc[2]];   
                        taken <= 1'b1;
                    end else begin
                        pc <= pc + 32'd4;  // FN & default
                        taken <= 1'b0;
                    end

                    out_instr <= instr;  
                    out_valid <= 1'b1;    // 现在除了flush, 固定都会给out_valid
                    out_pc <= pc;
                    
                    case(fetch_error)
                        2'b00: begin
                            exception_0 <= 1'b0;
                            exception_1 <= 1'b0;
                        end    
                        2'b01: begin
                            exception_0 <= 1'b1;
                            exception_1 <= 1'b0;
                        end
                        2'b10: begin
                            exception_0 <= 1'b0;
                            exception_1 <= 1'b1;
                        end
                            
                    endcase
                end
            end
        end
    end


// 状态 及 总线信号 赋值
    always @(*) begin

        next = state;
        fetch_valid = 1'b0;
        _fetch_done = 1'b0;
        _flush_ifu_blk = 1'b0;
        _flush_ifu_blk_flg = 1'b0;
        _btb_hit = 1'b0;
            
        case(state)
            IDLE: begin  // IFU 的 IDLE的作用就是等ready握手
                if((out_ready && !cbi) || (flush && cbi)) begin     // 这里因为cbi必然会被flush, 所以先把cbi卡在这里, 直到收到flush
                    next = FETCH;
                end
            end

            FETCH: begin
                fetch_valid = 1'b1;
                if(instr_valid) begin
                    _fetch_done = 1'b1;
                    next = IDLE;
                end
            end

            default: ;
        endcase



        // Veri
        if(flush && (state == FETCH && !instr_valid)) begin  // flush_save 是给正在访存, 不能及时冲刷准备的
            _flush_ifu_blk = 1'b1;
        end 
        if(flush_save) begin
            _flush_ifu_blk_flg = 1'b1;    
        end
         if(instr_valid && !flush && !flush_save && pc == btb_pc[pc[2]] && valid[pc[2]]) begin
            _btb_hit = 1'b1;
         end
    end



`ifdef NPC_PIPE_DEBUG
    always @(posedge clock) begin
        if (out_valid && (out_pc == 32'ha0017ff0))
            $display("[IFU] out_pc=%08x out_instr=%08x", out_pc, out_instr);
    end
`endif
endmodule



/* ==================== vsrc/pipeline/_IDU.v ==================== */
/*
设计:
提前做imm位扩展 & 提前做rs1和rs2的读取

在IDU进行RAW阻塞并且读取rdata2, 如果有bypass数据可以用, 则直接发送bypass的数据代替rdata2
*/

/* verilator lint_on UNUSEDSIGNAL */
module ysyx_26040135_IDU(
    input [31:0] in_pc,
    input [31:0] in_instr,
    input in_valid,
    output in_ready,

    output out_valid,
    input out_ready,
    output reg [31:0] out_pc,   // 这个pc可以赋值mepc

    input taken,
    output taken_out,
    
    input ifu_exception_0,
    input ifu_exception_1,

// opcodes  
// === Arithmetic & Logical (Integer Register-Immediate Instructions) ===
    output reg addi,
    output reg slti,
    output reg sltiu,
    output reg xori,
    output reg ori,
    output reg andi,
    output reg slli,
    output reg srli,
    output reg srai,

    // === Arithmetic & Logical (Integer Register-Register Instructions) ===
    output reg add,
    output reg sub,
    output reg sll,
    output reg slt,
    output reg sltu,
    output reg xor_inst, 
    output reg srl,
    output reg sra,
    output reg or_inst,  
    output reg and_inst, 

    // === Load & Store Instructions ===
    output reg lb,
    output reg lh,
    output reg lw,
    output reg lbu,
    output reg lhu,
    output reg sb,
    output reg sh,
    output reg sw,

    // === Conditional Branch Instructions ===
    output reg beq,
    output reg bne,
    output reg blt,
    output reg bge,
    output reg bltu,
    output reg bgeu,

    // === Jump Instructions ===
    output reg jal,
    output reg jalr,

    // === Upper Immediate Instructions ===
    output reg lui,
    output reg auipc,

    // === System & Environment Instructions ===
    output reg ebreak,
    output reg ecall,

    // === Previledged Instructions ===
    output reg csrrw,
    output reg csrrs,
    output reg csrrc,
    output reg mret,

    output reg fence_i,

    output reg exception_0,
    output reg exception_1,
    output reg exception_2,

// oprands  
    output reg[4:0] rd,
    // 这两个只给GPR传
    output reg[4:0] rs1,
    output reg[4:0] rs2,

// ⭐ 一条指令只用一个立即数, 在这里就按指令类型选好
    output reg[31:0] imm,

    output [31:0] out_instr
);

    assign in_ready  = out_ready;
    assign out_valid = in_valid;

    assign out_instr = in_instr;
    assign taken_out = taken;


    wire [6:0] opcode = in_instr[6:0];
    wire [2:0] funct3 = in_instr[14:12];
    wire [6:0] funct7 = in_instr[31:25];

    wire [31:0] immI_w   = {{20{in_instr[31]}}, in_instr[31:20]};
    wire [31:0] immU_w   = {in_instr[31:12], 12'b0};
    wire [31:0] immS_w   = {{20{in_instr[31]}}, in_instr[31:25], in_instr[11:7]};
    wire [31:0] immB_w   = {{20{in_instr[31]}}, in_instr[7], in_instr[30:25], in_instr[11:8], 1'b0};
    wire [31:0] immJ_w   = {{12{in_instr[31]}}, in_instr[19:12], in_instr[20], in_instr[30:21], 1'b0};
    wire [31:0] immCSR_w = {20'b0, in_instr[31:20]};

    reg [31:0] imm_w;
    always @(*) begin   // 选并阵
        case(opcode)
            7'b0110111: imm_w = immU_w;     // lui
            7'b0010111: imm_w = immU_w;     // auipc
            7'b1101111: imm_w = immJ_w;     // jal
            7'b1100011: imm_w = immB_w;     // branch
            7'b0100011: imm_w = immS_w;     // store
            7'b1110011: imm_w = immCSR_w;   // CSR
            default:    imm_w = immI_w;     // I-type / jalr / load
        endcase
    end


    always @(*) begin
        out_pc = in_pc;

        rd  = in_instr[11:7];
        rs1 = in_instr[19:15];
        rs2 = in_instr[24:20];

        imm = imm_w;

        addi     = 1'b0;
        slti     = 1'b0;
        sltiu    = 1'b0;
        xori     = 1'b0;
        ori      = 1'b0;
        andi     = 1'b0;
        slli     = 1'b0;
        srli     = 1'b0;
        srai     = 1'b0;

        add      = 1'b0;
        sub      = 1'b0;
        sll      = 1'b0;
        slt      = 1'b0;
        sltu     = 1'b0;
        xor_inst = 1'b0;
        srl      = 1'b0;
        sra      = 1'b0;
        or_inst  = 1'b0;
        and_inst = 1'b0;

        lb       = 1'b0;
        lh       = 1'b0;
        lw       = 1'b0;
        lbu      = 1'b0;
        lhu      = 1'b0;
        sb       = 1'b0;
        sh       = 1'b0;
        sw       = 1'b0;

        beq      = 1'b0;
        bne      = 1'b0;
        blt      = 1'b0;
        bge      = 1'b0;
        bltu     = 1'b0;
        bgeu     = 1'b0;

        jal      = 1'b0;
        jalr     = 1'b0;

        lui      = 1'b0;
        auipc    = 1'b0;

        ebreak   = 1'b0;
        ecall    = 1'b0;

        csrrw    = 1'b0;
        csrrs    = 1'b0;
        csrrc    = 1'b0;
        mret     = 1'b0;

        fence_i  = 1'b0;

        exception_0 = 1'b0;
        exception_1 = 1'b0;
        exception_2 = 1'b0;


        case(opcode)
            7'b0000000: begin   // exception 
                if(|in_instr[31:7] == 1'b0) begin
                    if(ifu_exception_0) begin
                        exception_0 = 1'b1;
                    end
                    else if(ifu_exception_1) begin
                        exception_1 = 1'b1;
                    end else begin
                        exception_2 = 1'b1;
                    end
                end else begin
                    exception_2 = 1'b1;
                end
            end

            7'b0001111: begin    // imm[11:0] rs1 001 rd 0001111 FENCE.I
                if(funct3 == 3'b001) begin
                    fence_i = 1'b1; 
                end else begin
                    exception_2 = 1'b1;
                end
            end  

            // === Upper Immediate ===
            7'b0010111: auipc = 1'b1;
            7'b0110111: lui = 1'b1;

            // === Jump ===
            7'b1101111: jal = 1'b1;
            7'b1100111: jalr = 1'b1;

            // === Branch ===
            7'b1100011: begin
                case(funct3)
                    3'b000: beq = 1'b1;
                    3'b001: bne = 1'b1;
                    3'b100: blt = 1'b1;
                    3'b101: bge = 1'b1;
                    3'b110: bltu = 1'b1;
                    3'b111: bgeu = 1'b1;
                    default: exception_2 = 1'b1;
                endcase
            end

            // === Load ===
            7'b0000011: begin
                case(funct3)
                    3'b000: lb = 1'b1;
                    3'b001: lh = 1'b1;
                    3'b010: lw = 1'b1;
                    3'b100: lbu = 1'b1;
                    3'b101: lhu = 1'b1;
                    default: exception_2 = 1'b1;
                endcase
            end

            // === Store ===
            7'b0100011: begin
                case(funct3)
                    3'b000: sb = 1'b1;
                    3'b001: sh = 1'b1;
                    3'b010: sw = 1'b1;
                    default: exception_2 = 1'b1;
                endcase
            end

            // === Register-Immediate (I-type) ===
            7'b0010011: begin
                case(funct3)
                    3'b000: addi = 1'b1;
                    3'b010: slti = 1'b1;
                    3'b011: sltiu = 1'b1;
                    3'b100: xori = 1'b1;
                    3'b110: ori = 1'b1;
                    3'b111: andi = 1'b1;
                    3'b001: begin
                        if(|funct7 == 0) begin
                            slli = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end 
                    3'b101: begin
                        if(|funct7 == 0) begin
                            srli = 1'b1;
                        end
                        else if(funct7 == 7'b0100000) begin
                            srai = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end

                    default: exception_2 = 1'b1;
                endcase
            end

            // === Register-Register (R-type) ===
            7'b0110011: begin
                case(funct3)
                    3'b000: begin
                        if(|funct7 == 0) begin
                            add = 1'b1;
                        end
                        else if(funct7 == 7'b0100000) begin
                            sub = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end
                    3'b001: begin
                        if(|funct7 == 0) begin
                            sll = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end
                    
                    3'b010: begin
                        if(|funct7 == 0) begin
                            slt = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end
                    3'b011: begin
                        if(|funct7 == 0) begin
                            sltu = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end
                    3'b100: begin
                        if(|funct7 == 0) begin
                            xor_inst = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end
                    3'b101: begin
                        if(|funct7 == 0) begin
                            srl = 1'b1;
                        end
                        else if(funct7 == 7'b0100000) begin
                            sra = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end

                    3'b110: begin
                        if(|funct7 == 0) begin
                            or_inst = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end

                    3'b111: begin
                        if(|funct7 == 0) begin
                            and_inst = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end

                    default: exception_2 = 1'b1;
                endcase
            end

            // === System ===
            7'b1110011: begin
                if (in_instr[31:7] == 25'b0000000000010000000000000) ebreak = 1'b1;
                else if (in_instr[31:7] == 25'b0011000000100000000000000) mret = 1'b1;
                else if (|in_instr[31:7] == 0) ecall = 1'b1;
                else if (funct3 == 3'b001) csrrw = 1'b1;
                else if (funct3 == 3'b010) csrrs = 1'b1;
                else if (funct3 == 3'b011) csrrc = 1'b1; 
                else begin
                    exception_2 = 1'b1;
                end
            end

            default: exception_2 = 1'b1;
        endcase
    end


`ifdef NPC_PIPE_DEBUG
    always @(*) begin
        if (in_valid && (in_pc == 32'ha0017ff0))
            $display("[IDU] in_pc=%08x in_instr=%08x exception_2=%b", in_pc, in_instr, exception_2);
    end
`endif
endmodule
/* verilator lint_on UNUSEDSIGNAL */


/* ==================== vsrc/pipeline/_EXU.v ==================== */
/*
    新pc的判断要加在这里, 如果有跳转则要推翻分支预测, 洗刷流水线
*/
/*
如果EX阶段未检测到RAW冒险, 则无需阻塞流水线, 这与上文的简单流水线一致
如果EX阶段检测到了RAW冒险, 并且存在某个阶段满足转发条件, 则无需阻塞流水线, 同时将转发的数据作为ID阶段的输出    可以来源于LSU或者EXU或者WBU
如果EX阶段检测到了RAW冒险, 但不存在满足转发条件的阶段, 则需要阻塞流水线
*/

module ysyx_26040135_EXU (

    input clock,
    input reset,

    input  [31:0] pc,   //
    input  [31:0] instr,

    input  [31:0] rdata1, 
    input  [31:0] rdata2,  ///

    input  [31:0] imm,

    input add, addi, sub, lui, auipc,
    input and_inst, or_inst, xor_inst, andi, ori, xori,
    input sll, srl, sra, slli, srli, srai,
    input slt, sltu, slti, sltiu,
    input jal, jalr,
    input lb, lh, lw, lbu, lhu,
    input sb, sh, sw,
    input beq, bne, blt, bge, bltu, bgeu,
    input ebreak, ecall, mret, fence_i,
    input csrrw, csrrs, csrrc,
    input exception_0, exception_1, exception_2,

    input [4:0] rd,
    input [4:0] rs1,
    input [4:0] rs2,


// 用于清除rd_list
    input wen,
    input [4:0] rd_wb,


    output reg [31:0] _mstatus, _mtvec, _mepc, _mcause,
    output reg [31:0] _mcycle, _mcycleh, _mvendorid, _marchid,
    output reg [31:0] _pc,
    output reg [31:0] _instr,
    output reg _new_instr,

    input in_valid,
    output reg in_ready,

    output reg out_valid,
    input out_ready,

    output is_ls,
    output reg io,
    output reg [1:0] io_type,
    output reg read_is_u,
    output reg [4:0] rd_out,
    output reg [31:0] lsu_wdata,
    output reg [31:0] lsu_addr,
    output reg [31:0] ic_wb_wdata,

    output reg [4:0] rs1_out,
    output reg [4:0] rs2_out,

    output reg flush,   //
    output reg [31:0] pc_flush,  //

    output reg ebreak_end,

    // 
    output reg ren,   // 使能读

    // btb (BTFN)
    output reg bt_valid,
    output reg [31:0] b_pc,
    output reg [31:0] b_target,
    input taken,

    // fence_i
    output reg icache_flush
);

    reg  _possible_branch_instr;
    reg  _compulsory_branch;
    reg  _optimisible_branch;

    reg _raw_block;

    // RAW
    reg [31:0] rd_list;
    reg [31:0] rd_amt;

    reg wen_save;
    reg [4:0] rd_wb_save;

    // input存储
    reg [31:0] mstatus, mepc, mcause, mtvec, mcycle, mcycleh, mvendorid, marchid;   // csr 都放到这里

    reg [31:0] pc_save;
    reg [31:0] imm_save;
    reg [31:0] instr_save;

    reg add_save, addi_save, sub_save, lui_save, auipc_save;
    reg and_inst_save, or_inst_save, xor_inst_save, andi_save, ori_save, xori_save;
    reg sll_save, srl_save, sra_save, slli_save, srli_save, srai_save;
    reg slt_save, sltu_save, slti_save, sltiu_save;
    reg jal_save, jalr_save;
    reg lb_save, lh_save, lw_save, lbu_save, lhu_save;
    reg sb_save, sh_save, sw_save;
    reg beq_save, bne_save, blt_save, bge_save, bltu_save, bgeu_save;
    reg ebreak_save, ecall_save, mret_save, fence_i_save;
    reg csrrw_save, csrrs_save, csrrc_save;
    reg exception_0_save, exception_1_save, exception_2_save;

    reg [4:0] rd_save;
    reg [4:0] rs1_save;
    reg [4:0] rs2_save;
    reg [31:0] csr_rst_save;

    reg [31:0] csrw_rst;

    reg taken_save;



    always @(*) begin   // 这个在没in握手的时候就完成, 握手时用csr_rst_save锁存
        case(imm[11:0])
            12'h300: csrw_rst = mstatus;
            12'h305: csrw_rst = mtvec;
            12'h341: csrw_rst = mepc;
            12'h342: csrw_rst = mcause;
            12'hb00: csrw_rst = mcycle;
            12'hb80: csrw_rst = mcycleh;
            12'hf11: csrw_rst = mvendorid;
            12'hf12: csrw_rst = marchid;
            default: csrw_rst = 32'b0;
        endcase
    end


    localparam IDLE = 3'b000, BLOCK = 3'b001, EX = 3'b011, BRANCH = 3'b010;   
    reg [2:0] state, next;

    always @(posedge clock or posedge reset) begin
        if(reset) begin
            out_valid <= 1'b0;
            in_ready <= 1'b1;

            rd_list <= 32'b0;
            rd_amt <= 32'b0;
            wen_save <= 1'b0;

            mstatus <= 32'h00001800;   
            mcycle <= 0;
            mcycleh <= 0;
            mvendorid <= 32'h79737978;
            marchid <= 32'h18d6687;   // id: ysyx_26040135

            state <= IDLE;

        end else begin
            {mcycleh, mcycle} <= {mcycleh, mcycle} + 64'd1;

            state <= next;

            if(in_ready && in_valid) begin

                in_ready <= 1'b0;
                pc_save    <= pc;
                instr_save <= instr;
                imm_save   <= imm;

                rd_save    <= rd;
                rs1_save   <= rs1;
                rs2_save   <= rs2;

                add_save      <= add;
                addi_save     <= addi;
                sub_save      <= sub;
                lui_save      <= lui;
                auipc_save    <= auipc;
                and_inst_save <= and_inst;
                or_inst_save  <= or_inst;
                xor_inst_save <= xor_inst;
                andi_save     <= andi;
                ori_save      <= ori;
                xori_save     <= xori;
                sll_save      <= sll;
                srl_save      <= srl;
                sra_save      <= sra;
                slli_save     <= slli;
                srli_save     <= srli;
                srai_save     <= srai;
                slt_save      <= slt;
                sltu_save     <= sltu;
                slti_save     <= slti;
                sltiu_save    <= sltiu;
                jal_save      <= jal;
                jalr_save     <= jalr;
                lb_save       <= lb;
                lh_save       <= lh;
                lw_save       <= lw;
                lbu_save      <= lbu;
                lhu_save      <= lhu;
                sb_save       <= sb;
                sh_save       <= sh;
                sw_save       <= sw;
                beq_save      <= beq;
                bne_save      <= bne;
                blt_save      <= blt;
                bge_save      <= bge;
                bltu_save     <= bltu;
                bgeu_save     <= bgeu;
                ebreak_save   <= ebreak;
                ecall_save    <= ecall;
                mret_save     <= mret;
                fence_i_save  <= fence_i;
                csrrw_save    <= csrrw;
                csrrs_save    <= csrrs;
                csrrc_save    <= csrrc;

                exception_0_save <= exception_0;
                exception_1_save <= exception_1;
                exception_2_save <= exception_2;

                csr_rst_save  <= csrw_rst;

                taken_save <= taken;
            end

        // ------------------------------------------

            if(out_ready && out_valid) begin  
                out_valid <= 1'b0;
                in_ready <= 1'b1;
            end

            if (state == BRANCH) begin
                if (is_nlwb | exception) begin
                    in_ready <= 1'b1;
                end else begin
                    out_valid <= 1'b1;
                end
            end

            if(wen) begin
                if(|rd_wb) begin // 不是0
                    wen_save <= 1'b1;
                    rd_wb_save <= rd_wb;
                end
            end

            if(state == EX) begin
                // 需要wb的instr  
                if(!is_nlwb && !write && (|rd_save)) begin  // 不是0
                    if(rd_list[rd_save]) begin          // 已经有没有完成的同一个rd了
                        rd_amt[rd_save] <= 1'b1;
                    end else begin
                        rd_list[rd_save] <= 1'b1;
                        rd_amt[rd_save] <= 1'b0;
                    end
                end 
            end else begin
                if(wen_save) begin
                    wen_save <= 1'b0;
                    if(rd_amt[rd_wb_save]) begin
                        rd_amt[rd_wb_save] <= 1'b0;
                    end else begin
                        rd_list[rd_wb_save] <= 1'b0;
                    end
                end
            end


            if(state == EX) begin   
                
                if(|csrr_wb_en) begin
                    case(imm_save[11:0])   // 这里对没有实现的csr, 默认忽略不写
                        12'h300: mstatus <= csrr_wb;
                        12'h305: mtvec <= csrr_wb;
                        12'h341: mepc <= csrr_wb;
                        12'h342: mcause <= csrr_wb;
                    endcase
                end

                if(ecall_save) begin
                    mepc <= pc_save;
                    mcause <= 32'hb;
                end
                if(ebreak_save) begin
                    mepc <= pc_save;
                    mcause <= 32'h3;
                end
                if(exception_0_save) begin
                    mepc <= pc_save;
                    mcause <= 32'h0;
                end
                if(exception_1_save) begin
                    mepc <= pc_save;
                    mcause <= 32'h1;
                end
                if(exception_2_save) begin
                    mepc <= pc_save;
                    mcause <= 32'h2;
                end

            end
        end
    end

    always @(*) begin
        next = state;

        ebreak_end = 1'b0;
        flush = 1'b0;
        _new_instr = 1'b0;
        ren = 1'b0;

        _possible_branch_instr = 1'b0;
        _optimisible_branch = 1'b0;
        _compulsory_branch = 1'b0;
        _raw_block = 1'b0;

        bt_valid = 1'b0;
        b_pc = 32'b0;
        b_target = 32'b0;

        icache_flush = 1'b0;
        
        case (state)
            IDLE: begin
                if(in_valid && in_ready) begin
                    _new_instr = 1'b1;
                    next = BLOCK;
                end
            end

            BLOCK: begin   
                if(gpr_read_valid) begin  // 没有RAW
                    next = EX;
                end 
            end

            EX: begin   
                next = BRANCH;
                if(ebreak_save) begin
                    ebreak_end = 1'b1;
                end
            end

            BRANCH: begin
                if(b_type) begin
                    bt_valid = 1'b1;
                    b_pc = pc_save;
                    b_target = add_rst_w_save;
                end
                flush = jalr_save | jal_save | (b_type & (br_taken != taken_save)) | fence_i_save | ebreak_save | ecall_save | mret_save |
                            exception_0_save | exception_1_save | exception_2_save;

                icache_flush = fence_i_save;
                next = IDLE;
            end
        endcase

        if(next == EX) begin
            ren = 1'b1;
        end

        if(state == EX) begin
            if(jal_save | jalr_save | ecall_save | mret_save | b_type) begin
                _possible_branch_instr = 1'b1;
            end
            if(jal_save | jalr_save | ecall_save | mret_save) begin
                _compulsory_branch = 1'b1;
            end
            if(b_type) begin
                _optimisible_branch = 1'b1;
            end
        end

        if(state == BLOCK) begin
            if(!gpr_read_valid) begin
                _raw_block = 1'b1;
            end
        end
    end 

    // ------------------------ 控制RAW阻塞的相关信号  
    wire read = lw_save | lh_save | lb_save | lbu_save | lhu_save;
    wire write = sw_save | sh_save | sb_save;
    assign is_ls = read | write;
    wire is_nlwb = beq_save | bne_save | blt_save | bge_save | bltu_save | bgeu_save | ecall_save | ebreak_save | fence_i_save | mret_save | exception;
    wire exception = exception_0_save | exception_1_save | exception_2_save;

    // rs 读寄存器相关
    wire nrs = jal_save | lui_save | auipc_save | fence_i_save | ecall_save | ebreak_save | exception;  // 这几个不需要读取, 没有gpr依赖问题
    wire r_type = add_save | sub_save | sll_save | slt_save | sltu_save | xor_inst_save | srl_save | sra_save | or_inst_save | and_inst_save;
    wire s_type = sb_save | sh_save | sw_save;
    wire b_type = beq_save | bne_save | blt_save | bge_save | bltu_save | bgeu_save;
    wire rsb_type = r_type | s_type | b_type;   // 要读rs1 和 rs2 的
    wire single_rs = ~rsb_type & ~nrs;    // ⭐: 注意, 这个是会有变化的, 如果其他类型支持的instr增加, 就不一定对了

    // gpr_read_valid = 没有 RAW 冒险 (注意: 不读 GPR 的指令也必须为 1, 否则会卡死)
    wire gpr_read_valid = !((rsb_type && (rd_list[rs1_save] || rd_list[rs2_save])) || (single_rs && rd_list[rs1_save]));   // 会读gpr且gpr存在io前后依赖问题





    // ------------------------ EX阶段的组合计算逻辑(EX)    ⭐: 这里用来计算的信号已经全部是寄存器信号了, 所以不会有向前的组合路径延伸

    wire [4:0] shamt_r = rdata2[4:0];
    wire [4:0] shamt_i = imm_save[4:0];
    wire [31:0] add1 = (auipc_save | jal_save | blt_save | bltu_save | bge_save | bgeu_save | bne_save | beq_save) ? pc_save : rdata1;
    wire [31:0] add2 = add_save ? rdata2 : imm_save;  
    wire [31:0] add_rst_w = add1 + add2;      // ⭐
    wire [31:0] sub_rst  = rdata1 - rdata2;
    wire [31:0] xor_rst  = rdata1 ^ rdata2;
    wire [31:0] xori_rst = rdata1 ^ imm_save;
    wire [31:0] or_rst   = rdata1 | rdata2;
    wire [31:0] ori_rst  = rdata1 | imm_save;
    wire [31:0] and_rst  = rdata1 & rdata2;
    wire [31:0] andi_rst = rdata1 & imm_save;

    wire [31:0] slt_rst   = {31'b0, cmp_lt};
    wire [31:0] sltu_rst  = {31'b0, cmp_ltu};
    wire [31:0] slti_rst  = {31'b0, ($signed(rdata1) < $signed(imm_save))};
    wire [31:0] sltiu_rst = {31'b0, (rdata1 < imm_save)};


    wire [31:0] sll_rst   = rdata1 << shamt_r;
    wire [31:0] slli_rst  = rdata1 << shamt_i;
    wire [31:0] srl_rst   = rdata1 >> shamt_r;
    wire [31:0] srli_rst  = rdata1 >> shamt_i;
    wire [31:0] sra_rst   = $signed(rdata1) >>> shamt_r;
    wire [31:0] srai_rst  = $signed(rdata1) >>> shamt_i;

    reg [31:0] csrr_wb;
    reg [2:0] csrr_wb_en;
    

    always @(*) begin
        if (lw_save || sw_save) begin
            io_type = 2'b10;
        end else if (lhu_save || lh_save || sh_save) begin
            io_type = 2'b01;
        end else if (lbu_save || lb_save || sb_save) begin
            io_type = 2'b00;
        end else begin
            io_type = 2'b11;
        end

        rs1_out = rs1_save;
        rs2_out = rs2_save;    

        io = read ? 1'b0 : 1'b1;

        read_is_u = (lhu_save | lbu_save) ? 1'b1 : 1'b0;
        rd_out = rd_save;

        lsu_wdata = rdata2;
        lsu_addr = add_rst_w_save;

        _mstatus = mstatus;
        _mtvec = mtvec;
        _mepc = mepc;
        _mcause = mcause;
        _mcycle = mcycle;
        _mcycleh = mcycleh;
        _mvendorid = mvendorid;
        _marchid = marchid;
        _pc = pc_save;
        _instr = instr_save;



        csrr_wb_en = {|{{5{csrrc_save}} & rs1_save}, |{{5{csrrs_save}} & rs1_save}, csrrw_save};

        case(csrr_wb_en) 
            3'b001: csrr_wb = rdata1;
            3'b010: csrr_wb = rdata1 | csr_rst_save;
            3'b100: csrr_wb = ~rdata1 & csr_rst_save;
            default: csrr_wb = '0;
        endcase


// ⭐: 大MUX, 待优化  and->or阵列(选并阵列)
        ic_wb_wdata = ({32{lui_save}} & imm_save) |   //
                ({32{add_save | addi_save | auipc_save}} & add_rst_w_save) |
                ({32{jalr_save | jal_save}} & pc_next_dft) |   //
                ({32{sub_save}} & sub_rst) |
                ({32{xor_inst_save}} & xor_rst) |
                ({32{xori_save}} & xori_rst) |
                ({32{or_inst_save}} & or_rst) |
                ({32{ori_save}} & ori_rst) |
                ({32{and_inst_save}} & and_rst) |
                ({32{andi_save}} & andi_rst) |
                ({32{sll_save}} & sll_rst) |
                ({32{slli_save}} & slli_rst) |
                ({32{srl_save}} & srl_rst) |
                ({32{srli_save}} & srli_rst) |
                ({32{sra_save}} & sra_rst) |
                ({32{srai_save}} & srai_rst) |
                ({32{slt_save}} & slt_rst) |
                ({32{slti_save}} & slti_rst) |
                ({32{sltu_save}} & sltu_rst) |
                ({32{sltiu_save}} & sltiu_rst) |
                ({32{csrrw_save | csrrs_save | csrrc_save}} & csr_rst_save);

    end

    reg [31:0] pc_next_dft;
    reg [31:0] add_rst_w_save;
    reg cmp_lt;
    reg cmp_eq;
    reg cmp_ltu;

    always @(posedge clock) begin
        if(state == EX) begin
            add_rst_w_save <= add_rst_w;
            pc_next_dft <= pc_save + 32'd4;
            cmp_lt <= ($signed(rdata1) < $signed(rdata2));
            cmp_ltu <= (rdata1 < rdata2);
            cmp_eq <= (rdata1 == rdata2);
        end
    end



    wire br_taken = (blt_save  &  cmp_lt) |
                    (beq_save  &  cmp_eq) |
                    (bne_save  & ~cmp_eq) |
                    (bge_save  & ~cmp_lt) |
                    (bltu_save &  cmp_ltu)|
                    (bgeu_save & ~cmp_ltu);

    always @(*) begin
        pc_flush = ({32{jalr_save }} & {add_rst_w_save[31:1], 1'b0}) |
                 ({32{jal_save | br_taken}} & add_rst_w_save) |
                 ({32{ecall_save | ebreak_save | exception_0_save | exception_1_save | exception_2_save}} & mtvec) |
                 ({32{mret_save }} & mepc) |
                 ({32{(b_type & ~br_taken) | fence_i_save}} & pc_next_dft);
    end

endmodule




/* ==================== vsrc/pipeline/_LSU.v ==================== */

/*
仅ls指令进入本级

实现:
如果是个读指令, 读完后就打包wdata传给wbu
如果是个写指令, 写完后恢复in_ready就行了

支持读写并行 [暂时ysyxsoc的3种存储设备不支持并行]
问题: 这样会产生存储器的RAW问题, 如果一个s指令还正在运行, l指令并行进来读, 就会出问题. 很简单, 看l_addr如果和现在的s_addr一样, 就阻塞l_addr
分l_in_valid & s_in_valid  
*/


module ysyx_26040135_AXI_LSU (
    output logic [31:0] bus_araddr,
    output logic bus_arvalid,
    input  logic bus_arready,
    output logic [3:0] bus_arid,
    output logic [7:0] bus_arlen,
    output logic [1:0] bus_arburst,
    output logic [2:0] bus_arsize,
    input  logic [31:0] bus_rdata,
    input  logic [1:0] bus_rresp,
    input  logic bus_rvalid,
    output logic bus_rready,
    input  logic [3:0] bus_rid,
    input  logic bus_rlast,
    output logic [31:0] bus_awaddr,
    output logic bus_awvalid,
    input  logic bus_awready,
    output logic [2:0] bus_awsize,
    output logic [3:0] bus_awid,
    output logic [7:0] bus_awlen,
    output logic [1:0] bus_awburst,
    output logic [31:0] bus_wdata,
    output logic [3:0] bus_wstrb,
    output logic bus_wvalid,
    input  logic bus_wready,
    output logic bus_wlast,
    input  logic [1:0] bus_bresp,
    input  logic bus_bvalid,
    output logic bus_bready,
    input  logic [3:0] bus_bid,
    
    input clock,
    input reset,

    input is_ls,   // 如果是ls, 则进入AW/AR, 如果不是则直接到WBU
    input io,
    input [1:0] io_type,
    input read_is_u,
    input [4:0] rd,
    input [31:0] lsu_wdata,   // rdata2
    input [31:0] lsu_addr,    // add_rst
    input [31:0] ic_wb_wdata,
    input [31:0] pc_in,

    input in_valid,
    output reg in_ready,

    output reg out_valid,
    input out_ready,


    output [31:0] wdata,  // 
    output [4:0] rd_out,  //

    output reg [31:0] pc_out
);

    reg io_save;
    reg [1:0] io_type_save;  
    reg read_is_u_save;

    reg [4:0] rd_save;
    reg [31:0] lsu_data_save;
    reg [31:0] lsu_addr_save;
    reg [31:0] ic_wb_wdata_save;

    assign rd_out = rd_save;

    reg [31:0] rdata_out;


// 状态
    typedef enum logic [2:0]{ 
        IDLE, AR, R, AW, W, B
    } state_t;
    state_t state, next;
    reg aw_done, w_done;              // AW / W 是否已被从设备收下(两者可能不同拍完成)
    reg aw_done_next, w_done_next;    // 组合下一拍值(供 always_ff 打拍)


    always @(posedge clock or posedge reset) begin
        if(reset) begin
            state <= IDLE;
            aw_done <= 1'b0;
            w_done  <= 1'b0;

            in_ready <= 1'b1;
            out_valid <= 1'b0;

        end else begin
            state <= next;
            aw_done <= aw_done_next;
            w_done  <= w_done_next;

            if(out_ready && out_valid) begin
                in_ready <= 1'b1;
                out_valid <= 1'b0;
            end

            if(in_valid && in_ready) begin   // 接受并保存
                io_save          <= io;
                io_type_save     <= io_type;
                read_is_u_save   <= read_is_u;
                rd_save          <= rd;
                lsu_data_save    <= lsu_wdata;
                lsu_addr_save    <= lsu_addr;
                ic_wb_wdata_save <= ic_wb_wdata;
                pc_out           <= pc_in;

                in_ready <= 1'b0;
                
                if(!is_ls) begin
                    out_valid <= 1'b1;
                end
            end

            if (state == R && bus_rvalid) begin
                if(bus_rresp == 2'b00) begin
                    rdata_out <= bus_rdata;
                    out_valid <= 1'b1;
                end else begin
                    in_ready <= 1'b1;
                end
            end
            
            if (state == B && bus_bvalid) begin
                in_ready <= 1'b1;
            end

        end
    end

    always @(*) begin
        bus_wstrb = 4'b0000;  
        bus_arsize = 3'b010;
        bus_awsize = 3'b010;

        if (io_save) begin
            case (io_type_save)
                2'b10: begin
                    bus_wstrb  = 4'b1111;
                    bus_awsize = 3'b010;
                end
                2'b01: begin
                    bus_wstrb  = (lsu_addr_save[1:0] == 2'b00) ? 4'b0011 : 4'b1100;
                    bus_awsize = 3'b001;
                end
                2'b00: begin
                    bus_wstrb  = 4'b0001 << lsu_addr_save[1:0];
                    bus_awsize = 3'b000;
                end
                default: ;
            endcase
        end else begin
            case(io_type_save)
                2'b10: bus_arsize = 3'b010;
                2'b01: bus_arsize = 3'b001;
                2'b00: bus_arsize = 3'b000;
                default: ;
            endcase
        end 
    end

    always @(*) begin

        bus_arvalid = 1'b0;
        bus_araddr = lsu_addr_save;
        bus_arid = 4'b0000;
        bus_arlen = 8'h00;
        bus_arburst = 2'b00;
        bus_rready = 1'b0;

        bus_awvalid = 1'b0;
        bus_awaddr = lsu_addr_save;
        bus_wdata = lsu_data_save << {lsu_addr_save[1:0], 3'b000};  // AXI 要求 wdata 里面的结构要是offset移位过后的
        bus_awid = 4'b0000;
        bus_awlen = 8'h00;
        bus_awburst = 2'b00;
        bus_wvalid = 1'b0;
        bus_bready = 1'b0;
        bus_wlast = 1'b1;

        next = state;
        aw_done_next = aw_done;
        w_done_next  = w_done;


        case(state)
            IDLE: begin
                aw_done_next = 1'b0;
                w_done_next  = 1'b0;
                if(in_valid && in_ready) begin   // 只有读写指令的时候才允许触发总线交互
                    if(is_ls) begin
                        if(!io) begin
                            next = AR;
                        end else begin
                            next = AW;
                        end   
                    end
                end
            end

            AR: begin
                bus_arvalid = 1'b1;
                if(bus_arready == 1'b1) begin
                    next = R;
                end
            end

            R: begin
                bus_rready = 1'b1;   
                if(bus_rvalid == 1'b1) begin           
                    next = IDLE;
                end
            end

            AW: begin
                if(!aw_done) bus_awvalid = 1'b1;
                if(!w_done)  bus_wvalid  = 1'b1;

                aw_done_next = aw_done | bus_awready;
                w_done_next  = w_done  | bus_wready;

                if(aw_done_next && w_done_next) begin
                    next = B;
                end
            end

            B: begin
                bus_bready = 1'b1;
                if(bus_bvalid == 1'b1) begin
                    next = IDLE;
                end
            end

            default: ;
        endcase

        // if(state != IDLE && lsu_addr_save >= 32'h10000000 && lsu_addr_save < 32'h10000fff) begin
        //     $display("LSU visit uart, %08x", lsu_addr_save);
        //     $finish;
        // end
    end

    wire [31:0] lsu_rdata_shifted;
    assign lsu_rdata_shifted = rdata_out >> {lsu_addr_save[1:0], 3'b000};

    wire is_word = (io_type_save == 2'b10);
    wire is_half = (io_type_save == 2'b01);
    wire is_byte = (io_type_save == 2'b00);

    wire [31:0] load_data =
        is_word ? rdata_out :
        is_half ? {{16{read_is_u_save ? 1'b0 : lsu_rdata_shifted[15]}},
                   lsu_rdata_shifted[15:0]} :
        is_byte ? {{24{read_is_u_save ? 1'b0 : lsu_rdata_shifted[7]}},
                   lsu_rdata_shifted[7:0]} : 32'b0;

    assign wdata = (io_type_save == 2'b11) ? ic_wb_wdata_save : load_data;
            
endmodule





/* ==================== vsrc/pipeline/_WBU.v ==================== */

module ysyx_26040135_WBU(
    input clock,
    input reset, 

    input in_valid,
    output reg in_ready,

    input [4:0] rd,
    input [31:0] wdata,
    input [31:0] pc_in,


    output reg wen,    // 这个信号同时也承担 wb_bypass_data_valid 的作用
    output reg [31:0] wdata_wb,
    output reg [4:0] rd_wb,

    output reg [31:0] pc_out

);


// state: IDLE  WB
    localparam IDLE = 1'b0, WB = 1'b1;
    reg state, next;
    

    always @(posedge clock or posedge reset) begin
        if(reset) begin
            in_ready <= 1'b1;
            state <= IDLE;

        end else begin  
            state <= next;
            if(in_ready && in_valid) begin
                in_ready <= 1'b0;
                rd_wb <= rd;
                wdata_wb <= wdata;
                pc_out <= pc_in;
            end

            
            if(state == WB) begin
                in_ready <= 1'b1;
            end
        end
    end

    always @(*) begin
        
        next = state;
        wen = 1'b0;

        case (state)
            IDLE: begin
                if(in_ready && in_valid) begin
                    next = WB;
                end
            end
            WB: begin    
                wen = 1'b1;
                next = IDLE;
            end
        endcase
    end



endmodule



/* ==================== vsrc/dbg_register.v ==================== */
module ysyx_26040135_dbg_register(
    input clock,
    input reset,
    input wen,
    input ren,
    
    input [4:0] raddr1,   // rs1
    input [4:0] raddr2,   // rs2
    input [4:0] waddr,    // rd 

    input [31:0] wdata, 
    output reg [31:0] rdata1,  
    output reg [31:0] rdata2,

    output [32*16-1 : 0] dbg_regs
);

    reg [31:0] gpr [15:0];
    wire [3:0] raddr1_idx = raddr1[3:0];
    wire [3:0] raddr2_idx = raddr2[3:0];
    wire [3:0] waddr_idx = waddr[3:0];

    wire wen_r = wen & (|waddr_idx);

    always @(posedge clock) begin
        if(ren) begin
            rdata1 <= gpr[raddr1_idx];
            rdata2 <= gpr[raddr2_idx];
        end
    end

    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin
            always @(posedge clock or posedge reset) begin 
                if(reset) begin
                    gpr[i] <= '0;
                end else begin
                    if(wen_r && (waddr_idx == i[3:0])) gpr[i] <= wdata;            
                end
            end
        end
    endgenerate


    genvar j;
    generate
        for (j = 0; j < 16; j = j + 1) begin
            assign dbg_regs[32*j +: 32] = gpr[j];
        end
    endgenerate

endmodule



/* ==================== vsrc/compo/icache.v ==================== */
/*
根据上述流程, 实现一个简单的icache, 块大小为4B, 共16个cache块. 
⭐: 本icache 只向 FLASH 和 SDRAM 提供缓存, 如果在其他空间, 则不调用缓存, 直接将指令沿着总线向下传递
Flash	              0x3000_0000~0x3fff_ffff    
SDRAM	              0xa000_0000~0xbfff_ffff

⭐: 实现时, 建议将相关参数实现成可配置的, 以便于后续评估不同配置参数的性能表现. 实现后, 尝试评估其性能表现.

IFU向icache发送取指请求

icache获得取指请求的地址后, 根据index部分索引出一个cache块, 判断其tag与请求地址的tag是否相同, 并检查该cache块是否有效. 若同时满足上述条件, 则命中, 跳转到第5步

通过总线在DRAM中读出请求所在的数据块

将该数据块填入相应cache块中, 更新元数据

向IFU返回取出的指令

⭐: 增加有关icache的 perf counter:
icache 的 hit数 和 miss数
icache 的 hit的CPI 和 miss的CPI


------------------------------------------------------------------------------------------------
⭐ 支持任意块大小(2 的幂, >= 4 字节):
    真正要调的参数只有 ICACHE_LINE_BYTES(块大小, 字节) 和 ICACHE_LINE_AMT(块数),
    offset/index/tag 的位宽和"一行几个 32 位字"全部推出来 -> 换块大小只改一个参数。

   块 > 4B 时:
     - 取的是**整行**: 用突发读(arlen = 一行几个字 - 1, arburst = INCR), 一拍收一个 32 位字,
       按拍号填进行里, 收到 rlast 才把 valid 置起来;
     - 返回给 IFU 时, 用地址里的 offset 从行里**选出**它要的那 32 位。
   块 = 4B 时这两件事都退化成原来的行为: arlen=0(单拍), 行里只有 1 个字, 选出来就是它本身。

⭐: 支持burst传输
2'b00 → FIXED
2'b01 → INCR
2'b10 → WRAP

*/

/*
一定要把cache的优化流程弄的非常熟, 做基于统计的优化, 
cache这里的 block, set-associative, agorithm(替换算法), 时序优化减少hit-time, multi_level, write_buf, 总面积 的 优化永远都是重点
cache一定是关键路径

一定要熟用cachesim
烂熟 统计->优化->统计->优化 的流程
*/

module ysyx_26040135_AXI_ICACHE (

    input clock, 
    input reset,

    input fetch_valid,
    output logic instr_valid,   // icache固定给一个周期
    output logic [31:0] instr,
    output logic [1:0] fetch_error,
    input [31:0] fetch_addr,
    output logic [31:0] mbus_araddr,
    output logic mbus_arvalid,
    input  logic mbus_arready,
    output logic [3:0] mbus_arid,
    output logic [7:0] mbus_arlen,
    output logic [1:0] mbus_arburst,
    output logic [2:0] mbus_arsize,
    input  logic [31:0] mbus_rdata,
    input  logic [1:0] mbus_rresp,
    input  logic mbus_rvalid,
    output logic mbus_rready,
    input  logic [3:0] mbus_rid,
    input  logic mbus_rlast,
    output logic [31:0] mbus_awaddr,
    output logic mbus_awvalid,
    input  logic mbus_awready,
    output logic [2:0] mbus_awsize,
    output logic [3:0] mbus_awid,
    output logic [7:0] mbus_awlen,
    output logic [1:0] mbus_awburst,
    output logic [31:0] mbus_wdata,
    output logic [3:0] mbus_wstrb,
    output logic mbus_wvalid,
    input  logic mbus_wready,
    output logic mbus_wlast,
    input  logic [1:0] mbus_bresp,
    input  logic mbus_bvalid,
    output logic mbus_bready,
    input  logic [3:0] mbus_bid,

    input icache_flush
);

    `ifndef ICACHE_LINE_BYTES   // 这个cache_line 是要整体传输的, 所以最好设置成总线带宽的倍数, 这样方便burst传输
        `define ICACHE_LINE_BYTES 16    // 对应 OFFSET
    `endif

    `ifndef ICACHE_LINE_AMT
        `define ICACHE_LINE_AMT 8    // 对应 INDEX
    `endif

    parameter ICACHE_LINE_BYTES = `ICACHE_LINE_BYTES;
    parameter ICACHE_LINE_AMT   = `ICACHE_LINE_AMT;

    localparam OFFSET_LEN      = $clog2(ICACHE_LINE_BYTES);     // 块内偏移位数
    localparam INDEX_LEN       = $clog2(ICACHE_LINE_AMT);       // 块索引位数
    localparam TAG_LEN         = 32 - INDEX_LEN - OFFSET_LEN;  // 标签位数

    localparam CACHE_LINE_BITS = ICACHE_LINE_BYTES * 8;         // 一行多少位
    localparam LINE_WORDS      = ICACHE_LINE_BYTES / 4;         // 一行几个 32 位字 = 突发拍数

    localparam BEAT_LEN        = (LINE_WORDS > 1) ? $clog2(LINE_WORDS) : 1;   // 表示突发拍数counter的位数

    localparam [7:0] ARLEN     = 8'(LINE_WORDS - 1);           // AXI 的 arlen = 拍数 - 1



    logic [CACHE_LINE_BITS-1:0] icache [0:ICACHE_LINE_AMT-1];     // icache

    logic [TAG_LEN-1:0]         tag    [0:ICACHE_LINE_AMT-1];
    logic                       valid  [0:ICACHE_LINE_AMT-1];


    logic [1:0]  rresp_save;
    logic [BEAT_LEN-1:0] beat;              // 突发读收counter



// 下面的这些都是从fetch_addr开始的, fetch_addr是连着pc(reg)的, bus,araddr在ifu访存(icache)期间不会改变

    logic [TAG_LEN-1:0]   current_tag;
    logic [INDEX_LEN-1:0] current_index;
    logic [31:0]          current_word;     // 行内第几个 32 位字

    assign current_tag   = fetch_addr[31:INDEX_LEN+OFFSET_LEN];
    assign current_index = fetch_addr[INDEX_LEN+OFFSET_LEN-1:OFFSET_LEN];
    assign current_word  = 32'(fetch_addr[OFFSET_LEN-1:0]) >> 2;   // 显式零扩展到 32 位再移位

    // 突发读的起始地址
    wire [31:0] line_addr = {fetch_addr[31:OFFSET_LEN], {OFFSET_LEN{1'b0}}};



    typedef enum logic [1:0]{ 
        IDLE, MISS_AR, MISS_R
    } state_t;
    state_t state, next;



    always_ff @( posedge clock or posedge reset ) begin
        if(reset) begin
            state <= IDLE;
            rresp_save <= 2'b00;

            for (int i = 0; i < ICACHE_LINE_AMT; i++) begin
                valid[i]  <= 1'b0;   // 只需给valid请零即可, 全部设置成脏数据
            end

        end else begin
            state <= next;

            if(state == IDLE && fetch_valid) begin
                rresp_save <= 2'b00;  
            end

            if(state == MISS_AR) begin   // 清掉上一次访存的残留状态 
                beat <= '0;
            end

            if(icache_flush) begin   // 遇到fence.i了
                for (int i = 0; i < ICACHE_LINE_AMT; i++) begin
                    valid[i]  <= 1'b0;   
                end
            end


            // burst每一拍
            if(state == MISS_R && mbus_rvalid) begin
                if(mbus_rresp == 2'b00) begin
                    icache[current_index][beat*32 +: 32] <= mbus_rdata;     // ⭐

                    if(mbus_rlast) begin
                        valid[current_index] <= 1'b1;   // 整行收齐了才算有效
                        tag[current_index]   <= current_tag;
                    end
                end else begin
                    rresp_save <= mbus_rresp;
                end
                beat <= mbus_rlast ? '0 : beat + 1'b1;
            end

        end
    end

    always_comb begin
        next = state;

        mbus_arvalid = 1'b0;
        mbus_araddr = line_addr;
        mbus_arid = 4'b0000;
        mbus_arlen = ARLEN;   // burst拍
        mbus_arsize = 3'b010;    // 每拍 4 字节
        mbus_arburst = 2'b01;   // INCR: 地址递增突发  
        mbus_rready = 1'b0;

        mbus_awvalid = 1'b0;
        mbus_awaddr = '0;
        mbus_wdata = '0;
        mbus_wstrb = '0;
        mbus_awid = 4'b0000;
        mbus_awsize = 3'b010;
        mbus_awlen = 8'h00;
        mbus_awburst = 2'b00;
        mbus_wvalid = 1'b0;
        mbus_bready = 1'b0;

        instr_valid = 1'b0;
        fetch_error = 2'b00;
        instr = 32'b0;

        case (state)
            IDLE: begin
                if(fetch_valid) begin      // 首先tag要和当下同一个index的cache_line存储的tag要一样, 其次要valid (是干净数据)
                    if(fetch_addr[1:0] != 2'b00) begin
                        instr_valid = 1'b1;
                        instr = '0;
                        fetch_error = 2'b01;
                    end
                    else if(rresp_save != 2'b00) begin
                        instr_valid = 1'b1;
                        instr = '0;
                        fetch_error = 2'b10;
                    end
                    else if(current_tag == tag[current_index] && valid[current_index] == 1'b1) begin    // cache hit
                        instr_valid = 1'b1;
                        instr = icache[current_index][current_word*32 +: 32]; 
                    end else begin
                        next = MISS_AR;     // cache miss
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
                if(mbus_rvalid) begin
                    mbus_rready = 1'b1;
                    if(mbus_rlast) begin
                        next = IDLE;   // 这里icache处理完cache miss, 直接回到IDLE去读一遍给IFU
                    end 
                end
            end

            default: ;

        endcase
    end

endmodule

/* ==================== vsrc/compo/clint.v ==================== */

module ysyx_26040135_AXI_CLINT (
    input  logic [31:0] bus_araddr,
    input  logic bus_arvalid,
    output logic bus_arready,
    input  logic [3:0] bus_arid,
    input  logic [7:0] bus_arlen,
    input  logic [1:0] bus_arburst,
    input  logic [2:0] bus_arsize,
    output logic [31:0] bus_rdata,
    output logic [1:0] bus_rresp,
    output logic bus_rvalid,
    input  logic bus_rready,
    output logic [3:0] bus_rid,
    output logic bus_rlast,
    input  logic [31:0] bus_awaddr,
    input  logic bus_awvalid,
    output logic bus_awready,
    input  logic [2:0] bus_awsize,
    input  logic [3:0] bus_awid,
    input  logic [7:0] bus_awlen,
    input  logic [1:0] bus_awburst,
    input  logic [31:0] bus_wdata,
    input  logic [3:0] bus_wstrb,
    input  logic bus_wvalid,
    output logic bus_wready,
    input  logic bus_wlast,
    output logic [1:0] bus_bresp,
    output logic bus_bvalid,
    input  logic bus_bready,
    output logic [3:0] bus_bid,

    input clock, 
    input reset
);

    parameter [31:0] MTIME_ADDR  = 32'h0200_0000;  
    parameter [31:0] MTIMEH_ADDR = 32'h0200_0004;   


    reg [63:0] mtime;
    reg [31:0] araddr_save;

    always_ff @(posedge clock or posedge reset) begin
        if(reset) begin
            mtime <= 64'b0;
        end else begin
            mtime <= mtime + 64'b1;
        end
    end


    typedef enum logic [1:0] {
        IDLE, R
    } state_t;
    state_t state, next;


    always_ff @(posedge clock or posedge reset) begin
        if(reset) begin
            state <= IDLE;
        end
        else begin
            state <= next;

            if(bus_arvalid && bus_arready) begin
                araddr_save <= bus_araddr;
            end

        end
    end


    always_comb begin
        bus_arready = 1'b0;

        bus_rvalid  = 1'b0;
        bus_rdata   = 32'b0;
        bus_rresp   = 2'b00;
        bus_rlast   = 1'b0;     
        bus_rid     = 4'b0;

        bus_awready = 1'b0;
        bus_wready  = 1'b0;
        bus_bvalid  = 1'b0;
        bus_bid     = 4'b0;
        bus_bresp   = 2'b00;

        next = state;

        case(state)
            IDLE: begin
                if(bus_arvalid) begin
                    bus_arready = 1'b1;
                    next = R;
                end
            end

            R: begin
                bus_rvalid = 1'b1;
                bus_rlast  = 1'b1;   

                if(araddr_save == MTIME_ADDR) begin
                    bus_rdata = mtime[31:0];
                end
                else if(araddr_save == MTIMEH_ADDR) begin
                    bus_rdata = mtime[63:32];
                end
                else begin
                    bus_rresp = 2'b10;
                end

                if(bus_rready) begin
                    next = IDLE;
                end
            end

            default: ;
        endcase
    end

endmodule




/* ==================== vsrc/compo/xbar.v ==================== */

module ysyx_26040135_AXI4_Xbar (
    input  logic clock,
    input  logic reset,
    input  logic [31:0] ifu_s_araddr,
    input  logic ifu_s_arvalid,
    output logic ifu_s_arready,
    input  logic [3:0] ifu_s_arid,
    input  logic [7:0] ifu_s_arlen,
    input  logic [1:0] ifu_s_arburst,
    input  logic [2:0] ifu_s_arsize,
    output logic [31:0] ifu_s_rdata,
    output logic [1:0] ifu_s_rresp,
    output logic ifu_s_rvalid,
    input  logic ifu_s_rready,
    output logic [3:0] ifu_s_rid,
    output logic ifu_s_rlast,
    input  logic [31:0] ifu_s_awaddr,
    input  logic ifu_s_awvalid,
    output logic ifu_s_awready,
    input  logic [2:0] ifu_s_awsize,
    input  logic [3:0] ifu_s_awid,
    input  logic [7:0] ifu_s_awlen,
    input  logic [1:0] ifu_s_awburst,
    input  logic [31:0] ifu_s_wdata,
    input  logic [3:0] ifu_s_wstrb,
    input  logic ifu_s_wvalid,
    output logic ifu_s_wready,
    input  logic ifu_s_wlast,
    output logic [1:0] ifu_s_bresp,
    output logic ifu_s_bvalid,
    input  logic ifu_s_bready,
    output logic [3:0] ifu_s_bid,
    input  logic [31:0] lsu_s_araddr,
    input  logic lsu_s_arvalid,
    output logic lsu_s_arready,
    input  logic [3:0] lsu_s_arid,
    input  logic [7:0] lsu_s_arlen,
    input  logic [1:0] lsu_s_arburst,
    input  logic [2:0] lsu_s_arsize,
    output logic [31:0] lsu_s_rdata,
    output logic [1:0] lsu_s_rresp,
    output logic lsu_s_rvalid,
    input  logic lsu_s_rready,
    output logic [3:0] lsu_s_rid,
    output logic lsu_s_rlast,
    input  logic [31:0] lsu_s_awaddr,
    input  logic lsu_s_awvalid,
    output logic lsu_s_awready,
    input  logic [2:0] lsu_s_awsize,
    input  logic [3:0] lsu_s_awid,
    input  logic [7:0] lsu_s_awlen,
    input  logic [1:0] lsu_s_awburst,
    input  logic [31:0] lsu_s_wdata,
    input  logic [3:0] lsu_s_wstrb,
    input  logic lsu_s_wvalid,
    output logic lsu_s_wready,
    input  logic lsu_s_wlast,
    output logic [1:0] lsu_s_bresp,
    output logic lsu_s_bvalid,
    input  logic lsu_s_bready,
    output logic [3:0] lsu_s_bid,
    output logic [31:0] m_m_araddr,
    output logic m_m_arvalid,
    input  logic m_m_arready,
    output logic [3:0] m_m_arid,
    output logic [7:0] m_m_arlen,
    output logic [1:0] m_m_arburst,
    output logic [2:0] m_m_arsize,
    input  logic [31:0] m_m_rdata,
    input  logic [1:0] m_m_rresp,
    input  logic m_m_rvalid,
    output logic m_m_rready,
    input  logic [3:0] m_m_rid,
    input  logic m_m_rlast,
    output logic [31:0] m_m_awaddr,
    output logic m_m_awvalid,
    input  logic m_m_awready,
    output logic [2:0] m_m_awsize,
    output logic [3:0] m_m_awid,
    output logic [7:0] m_m_awlen,
    output logic [1:0] m_m_awburst,
    output logic [31:0] m_m_wdata,
    output logic [3:0] m_m_wstrb,
    output logic m_m_wvalid,
    input  logic m_m_wready,
    output logic m_m_wlast,
    input  logic [1:0] m_m_bresp,
    input  logic m_m_bvalid,
    output logic m_m_bready,
    input  logic [3:0] m_m_bid,
    output logic [31:0] clint_m_araddr,
    output logic clint_m_arvalid,
    input  logic clint_m_arready,
    output logic [3:0] clint_m_arid,
    output logic [7:0] clint_m_arlen,
    output logic [1:0] clint_m_arburst,
    output logic [2:0] clint_m_arsize,
    input  logic [31:0] clint_m_rdata,
    input  logic [1:0] clint_m_rresp,
    input  logic clint_m_rvalid,
    output logic clint_m_rready,
    input  logic [3:0] clint_m_rid,
    input  logic clint_m_rlast,
    output logic [31:0] clint_m_awaddr,
    output logic clint_m_awvalid,
    input  logic clint_m_awready,
    output logic [2:0] clint_m_awsize,
    output logic [3:0] clint_m_awid,
    output logic [7:0] clint_m_awlen,
    output logic [1:0] clint_m_awburst,
    output logic [31:0] clint_m_wdata,
    output logic [3:0] clint_m_wstrb,
    output logic clint_m_wvalid,
    input  logic clint_m_wready,
    output logic clint_m_wlast,
    input  logic [1:0] clint_m_bresp,
    input  logic clint_m_bvalid,
    output logic clint_m_bready,
    input  logic [3:0] clint_m_bid
);

    assign clint_m_awaddr = 32'b0;
    assign clint_m_awid = 4'h0;
    assign clint_m_awlen = 8'h00;
    assign clint_m_awsize = 3'b000;
    assign clint_m_awburst = 2'b00;
    assign clint_m_awvalid = 1'b0;
    assign clint_m_wdata = 32'b0;
    assign clint_m_wstrb = 4'b0;
    assign clint_m_wlast = 1'b0;
    assign clint_m_wvalid = 1'b0;
    assign clint_m_bready = 1'b0;

    assign m_m_awaddr = lsu_s_awaddr;
    assign m_m_awid = lsu_s_awid;
    assign m_m_awlen = lsu_s_awlen;
    assign m_m_awsize = lsu_s_awsize;
    assign m_m_awburst = lsu_s_awburst;
    assign m_m_awvalid = lsu_s_awvalid;
    assign lsu_s_awready = m_m_awready;

    assign m_m_wdata = lsu_s_wdata;
    assign m_m_wstrb = lsu_s_wstrb;
    assign m_m_wlast = lsu_s_wlast;
    assign m_m_wvalid = lsu_s_wvalid;
    assign lsu_s_wready = m_m_wready;

    assign lsu_s_bid = m_m_bid;
    assign lsu_s_bresp = m_m_bresp;
    assign lsu_s_bvalid = m_m_bvalid;
    assign m_m_bready = lsu_s_bready;



// 现在这个xbar的渡口带宽受限, 不支持并行读

    typedef enum logic [1:0] {
        IDLE = 2'b00,
        R_IFU = 2'b01,
        R_LSU = 2'b10
    } state_t;

    state_t state, next;
    logic sel_clint;      

    always_ff @(posedge clock or posedge reset) begin
        if (reset) begin
            state <= IDLE;
            sel_clint <= 1'b0;
        end else begin
            state <= next;

            if (state == IDLE) begin
                if (state == IDLE) begin
                    if (ifu_s_arvalid) begin          
                        sel_clint <= 1'b0;
                    end 
                    else if (lsu_s_arvalid) begin
                        sel_clint <= (lsu_s_araddr[31:16] == 16'h0200);
                    end
                end
            end
        end
    end

    wire sel_lsu = (state == R_LSU);
    wire sel_ifu = (state == R_IFU);


    // 状态跳转逻辑
    always_comb begin
        next = state;

        case (state)
            IDLE: begin
                if (ifu_s_arvalid) begin   // ifu优先
                    next = R_IFU;
                end else if (lsu_s_arvalid) begin
                    next = R_LSU; 
                end 
            end
            R_IFU: begin   // IFU只对接系统总线
                if (ifu_s_rvalid && ifu_s_rready && ifu_s_rlast) begin
                    next = IDLE;
                end
            end
            R_LSU: begin  // 根据地址选择和clint或者系统总线握手
                if (lsu_s_rvalid && lsu_s_rready && lsu_s_rlast) begin
                    next = IDLE;
                end
            end
            default: ;
        endcase
    end

    assign clint_m_arvalid = sel_clint & sel_lsu & lsu_s_arvalid;   // 到了LSU状态, sel_clint才有效, 这个时候如果地址是clint的地址, 才把arvalid转发给clint
    assign clint_m_araddr = lsu_s_araddr;
    assign clint_m_arid = lsu_s_arid;
    assign clint_m_arlen = lsu_s_arlen;
    assign clint_m_arsize = lsu_s_arsize;
    assign clint_m_arburst = lsu_s_arburst;
    assign clint_m_rready = lsu_s_rready;

    assign m_m_arvalid = !sel_clint & ((sel_lsu & lsu_s_arvalid) | (sel_ifu && ifu_s_arvalid));  // 同样, 到状态才允许握手
    assign m_m_araddr = sel_lsu ? lsu_s_araddr : ifu_s_araddr;
    assign m_m_arid = sel_lsu ? lsu_s_arid : ifu_s_arid;
    assign m_m_arlen = sel_lsu ? lsu_s_arlen : ifu_s_arlen;
    assign m_m_arsize = sel_lsu ? lsu_s_arsize : ifu_s_arsize;
    assign m_m_arburst = sel_lsu ? lsu_s_arburst : ifu_s_arburst;
    assign m_m_rready =  sel_lsu ? lsu_s_rready : ifu_s_rready;

    // 确定状态才把ready信号放出来允许握手
    assign lsu_s_arready = sel_lsu & (sel_clint ? clint_m_arready : m_m_arready);
    assign lsu_s_rdata = sel_clint ? clint_m_rdata : m_m_rdata;
    assign lsu_s_rid = sel_clint ? clint_m_rid : m_m_rid;
    assign lsu_s_rresp = sel_clint ? clint_m_rresp : m_m_rresp;
    assign lsu_s_rlast = sel_clint ? clint_m_rlast : m_m_rlast;
    assign lsu_s_rvalid = sel_clint ? clint_m_rvalid : m_m_rvalid;

    assign ifu_s_arready = sel_ifu & m_m_arready;
    assign ifu_s_rdata = m_m_rdata;
    assign ifu_s_rid = m_m_rid;
    assign ifu_s_rresp = m_m_rresp;
    assign ifu_s_rlast = m_m_rlast;
    assign ifu_s_rvalid = m_m_rvalid;

endmodule


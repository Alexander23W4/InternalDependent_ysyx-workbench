#include "/home/wang/InternalDependent_ysyx-workbench/npc/include/_All.h"

// 命令行里的 .bin 路径
static char *image_path = NULL;
NPC_status Status = NPC_NORM;
uint64_t instr_amt = 0;    
int new_instr = 0;
int wen = 0;

CPU_state cpu = {};
CPU_state d_status = {};
int endprog = 0; 
int instr = 0;

int ifu_out_valid = 0;
int exu_in_ready = 0;
int exu_out_valid = 0;
int lsu_in_ready = 0;
int lsu_out_valid = 0;
int wbu_in_ready = 0;

uint32_t ifu_stall = 0;
uint32_t exu_stall = 0;
uint32_t lsu_stall = 0;
uint32_t wbu_stall = 0;

/*
多少比例的已经fetch的instr会被flush
多少比例的flush在到来的时候, 还要受ifu阻挡, 变成flush_save, 也可以统计flush_save存在的时间, 看flush_save被阻挡多长时间, 那么如果flush数量变少, 有多少提高
看现在可能产生flush的指令有多少, 最终产生flush的比例有多少, flush占比有多少, 改善branch-prediction算法可能带来多少提升

*/
int fetch_done = 0;
int flush = 0;
int flush_ifu_blk = 0;
int flush_ifu_blk_flg = 0;
int possible_branch_instr = 0;
int compulsory_branch = 0;
int optimisible_branch = 0;
int btb_hit = 0;
int raw_block = 0;

uint32_t fetch_amt = 0;
uint32_t flush_amt = 0;
uint32_t flush_ifu_blk_amt = 0;
uint32_t flush_ifu_blk_flg_amt = 0;
uint32_t possible_branch_instr_amt = 0;
uint32_t compulsory_branch_amt = 0;
uint32_t optimisible_branch_amt = 0;
uint32_t btb_hit_amt = 0;
uint32_t raw_block_amt = 0;

static int boot_cycle;

void _init(int argc, char** argv){
    parse_args(argc, argv);  
    load_flash(image_path); 
    reset();   
}

void main_loop(){   // 如果碰到 NPC_END或者NPC_CRASH都要自觉return出去
    do{
        tick();
        top->check_pipeline_bottleneck(&ifu_out_valid, &exu_in_ready, &exu_out_valid, &lsu_in_ready, &lsu_out_valid, &wbu_in_ready);
        cal_stall();
        
        top->check_flush(&flush, &fetch_done, &flush_ifu_blk, &flush_ifu_blk_flg, &possible_branch_instr, &compulsory_branch, &optimisible_branch, &btb_hit, &raw_block);
        cal_flush();
        
        top->check_halt(&endprog);
        // 取EXU的
        top->debug_read_all((int *)cpu.gpr, (int *)&cpu.pc, (int *)&cpu.mstatus, (int *)&cpu.mepc,
                        (int *)&cpu.mcause, (int *)&cpu.mtvec, (long long *)&cpu.mcycle, &instr);    // 这里的p取的是exu的pc, 所以这里截取的流水线是exu接收到新instr时

        // EXU新收一个instr, 算作一个新instr
        top->check_new_instr(&new_instr);
        top->check_wen(&wen);

        if(new_instr){
            // printf("PC: [0x%08x]\n", cpu.pc); 
            // printf("CYCLES: %d\n", cpu.mcycle);
            // prt_gprs();    // 截取exu, 能够输出每一个instr对应的instr, pc, 但是gpr不一定是该instr对应的
            instr_amt++;   // 截取exu的意义, 统计instr数.  
        }
        if(endprog){
            Status = NPC_END;
            printf("%s", ANSI_FMT("Hit ebreak instr, program end.\n", ANSI_FG_YELLOW));
        }

        // if(cpu.pc == 0 || (cpu.pc >= 0x30000000 && cpu.pc <= 0x30000034) || (cpu.pc >= 0xa0000000 && cpu.pc <= 0xa00000d8)){

        // } else {
        //     printf("[OUT OF BOOTLOADER]: %08x\n", cpu.pc);
        // }

        // if(cpu.pc == 0xa00000b8){
        //     boot_cycle++;
        //     printf("BOOT CYCLE: %d\n", boot_cycle);
        // }

        // 想要知晓掌控大TB进程
        // 抓第一次跳转到 pc=0 (说明 mtvec 还是 0 时有异常发生)
        // {
        //     static uint32_t last_pc = 0xffffffff;
        //     if (cpu.pc == 0 && last_pc != 0) {
        //         printf("[TRAP->0] cyc=%d mepc=%08x mcause=%d mtvec=%08x a0=%08x ra=%08x\n",
        //                cpu.mcycle, cpu.mepc, cpu.mcause, cpu.mtvec, cpu.gpr[10], cpu.gpr[1]);
        //     }
        //     last_pc = cpu.pc;
        // }

        // 看 bootloader 里 _boot_copy 的进度 (a0=src, a1=dst, a2=left)
        // if (cpu.pc >= 0xa0000000 && cpu.pc < 0xa00000e0 && (cpu.mcycle % 200000 == 0)) {
        //     printf("[BOOT] cyc=%d pc=%08x src=%08x dst=%08x left=%08x\n",
        //            cpu.mcycle, cpu.pc, cpu.gpr[10], cpu.gpr[11], cpu.gpr[12]);
        // }

        // if(cpu.mcycle % 1000000 == 0){
        //     printf("CYCLES: %d  pc=%08x a0=%08x a1=%08x a2=%08x a4=%08x\n",
        //            cpu.mcycle, cpu.pc, cpu.gpr[10], cpu.gpr[11], cpu.gpr[12], cpu.gpr[14]);
        // }

        // if(cpu.pc == 0xa0056828){
        //     printf("PUTCH\n");
        // }

        // if(cpu.pc == 0xa005708c){
        //     printf("PRINTF\n");
        // }

        // if(cpu.pc == 0 && cpu.mcycle > 6000000){
        //     printf("ZERO!!\n");
        //     printf("CYCLES: %d\n", cpu.mcycle);
        //     Status = NPC_CRASH;
        //     endprog = 1;
        // }

    #if DIFFTEST

        if(wen){   // 这里进行difftest
            tick();  // 再下一个周期, 才能够写回
            top->difftest_read_gpr((int *)d_status.gpr, (int *)&d_status.pc);   // DPI 的签名是 int* / int*, pc 要取地址
            pipeline_difftest_step();  // 驱动ref行进到位并且进行status的比较.  这里的ref不用nemu, 用单周期cpu
        }

    #endif

    } while(!endprog);
}


// ------------------------------------------------------------------------------------

void parse_args(int argc, char *argv[]) {
    assert(argc >= 2);
    printf("%s", ANSI_FMT("ARGS: \n", ANSI_FG_CYAN));
    for (int i = 0; i < argc; i++)
    {
        printf("Argument[%d]: %s\n", i, argv[i]);
    }

    static struct option last_options[] = {
        {"diff",     required_argument, NULL, 'd'},
        {0,          0,                 NULL,  0 }
    };

    int o;
    while ((o = getopt_long(argc, argv, "-bd:h", last_options, NULL)) != -1) {
        switch (o) {
            case 'd':
                diff_so_file = optarg;
                printf("%s", ANSI_FMT("[NPC] Using Difftest REF: ", ANSI_FG_CYAN));
                printf("%s\n", diff_so_file);
                break;
            case 1:                          // ⭐ 非选项参数: AM 生成的 .bin 路径
                image_path = optarg;         // (getopt 用了前导 '-', 非选项会以 o==1 返回)
                break;
        }
    }
}    

void reset(){
    top->reset = 1;
    top->ref_rst = 1;

    for (int i = 0; i < 20; i++) {
        tick();
        ref_tick();
    }
    top->ref_rst = 0;
    top->reset = 0;
    top->debug_read_all((int *)cpu.gpr, (int *)&cpu.pc, (int *)&cpu.mstatus, (int *)&cpu.mepc,
                        (int *)&cpu.mcause, (int *)&cpu.mtvec, (long long *)&cpu.mcycle, &instr);

    printf("Reset Released. Starting execution...\n");
}

void end_process(){
    final_check();
    statistical_print();   // 性能统计输出

    wave_close();      

    top->final();
    delete top;
}
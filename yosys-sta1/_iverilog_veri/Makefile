
IVERILOG=/home/wang/oss-cad-suite/bin/iverilog
VVP=/home/wang/oss-cad-suite/bin/vvp

# IVERILOG=iverilog
# VVP=vvp

SOURCES=$(shell find ./ -type f \( -name "*.v" -o -name "*.sv" \) | sort)

FLAGS=-g2012 -Wall -o

RESULT= ./result/npc.vvp

TOP=top

WAVE_FILE = wave.vcd
WAVE_EN   ?= 0
WAVE_START ?= 0
WAVE_END   ?= 2000
CLK_HALF   ?= 1

WAVE_FLAGS = -Ptop.WAVE_EN=$(WAVE_EN) -Ptop.WAVE_START=$(WAVE_START) \
             -Ptop.WAVE_END=$(WAVE_END) -Ptop.CLK_HALF=$(CLK_HALF)


PROG       = microbench
ARCH       = riscv32e-npc
ELF_SOURCE = /home/wang/InternalDependent_ysyx-workbench/am-kernels/benchmarks/microbench

ELF = ./$(PROG)-$(ARCH).elf         
HEX = ram_init.hex
BASE = 0x80000000                 

DEBUG=0
DEBUG_FLAG=$(if $(filter 0,$(DEBUG)),,-Ptop.DEBUG_CYC=40)

GTKW_FILE   ?= wave.gtkw
GTKW_PERSIST ?= ./scripts/gtkw_persist.py
RC_FILE      ?= ./trace.rc


TXT = ./$(PROG)-$(ARCH).txt

.PHONY: elf txt hex run trace spin clean clean_elf

# 只编译不仿真: 生成 ELF + 反汇编 txt, 拷到本目录
elf:
	$(MAKE) -C $(ELF_SOURCE) ARCH=$(ARCH)
	cp $(ELF_SOURCE)/build/$(PROG)-$(ARCH).elf .
	cp $(ELF_SOURCE)/build/$(PROG)-$(ARCH).txt .
	@echo "[elf] $(PROG)-$(ARCH).elf / .txt 已就绪"

# 反汇编(如果 build 里没有就自己 objdump)
txt: elf
	@test -f $(TXT) || riscv64-unknown-elf-objdump -d $(PROG)-$(ARCH).elf > $(TXT)
	@echo "[txt] $(TXT)"

# 生成 $readmemh 用的镜像: objcopy -O verilog + --adjust-vma 把基址挪到 0
hex: elf
	riscv64-unknown-elf-objcopy -O verilog --adjust-vma=-$(BASE) $(PROG)-$(ARCH).elf $(HEX)
	@echo "[hex] $(HEX) 生成完成"

clean:
	rm -f $(ELF) $(TXT) $(HEX) $(RESULT) ./wave.vcd


run: hex
	$(IVERILOG) $(FLAGS) $(RESULT) -s $(TOP) $(WAVE_FLAGS) $(DEBUG_FLAG) $(SOURCES)
	$(VVP) $(RESULT)



# 波形查看: 先清 wave.gtkw 里过期的 dumpfile 元信息(不补回信号), 再带 save + rc 打开
#   trace.rc 里 use_big_fonts on -> 每行波形更高(和 npc 一样)
trace:
	@python3 $(GTKW_PERSIST) $(WAVE_FILE) $(GTKW_FILE)
	gtkwave $(WAVE_FILE) $(GTKW_FILE) $(RC_FILE) -7

# 找出卡死时在不停转的信号: 先 make run WAVE_EN=1 WAVE_END=0 跑到卡住(Ctrl-C), 再 make spin
SPIN_TOP ?= 15
spin:
	@python3 ./scripts/find_spin.py $(WAVE_FILE) $(SPIN_TOP)

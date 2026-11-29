
IVERILOG=/home/wang/oss-cad-suite/bin/iverilog
VVP=/home/wang/oss-cad-suite/bin/vvp

SOURCES=$(shell find ./ -type f \( -name "*.v" -o -name "*.sv" \) | sort)

FLAGS=-g2012 -Wall -o

RESULT= ./result/npc.vvp

TOP=top

WAVE_FILE=wave.vcd


PROG       = microbench
ARCH       = riscv32e-npc
ELF_SOURCE = /home/wang/InternalDependent_ysyx-workbench/am-kernels/benchmarks/microbench

ELF = ./$(PROG)-$(ARCH).elf         
HEX = ram_init.hex
BASE = 0x80000000                 

DEBUG=1
DEBUG_FLAG=$(if $(filter 0,$(DEBUG)),,-Ptop.DEBUG_CYC=40)

$(ELF):
	$(MAKE) -C $(ELF_SOURCE) ARCH=$(ARCH)
	cp $(ELF_SOURCE)/build/$(ELF) $@

hex: $(ELF)
	riscv64-unknown-elf-objcopy -O verilog --adjust-vma=-$(BASE) $< $(HEX)

clean:
	rm -f $(ELF) $(HEX) $(RESULT)


run: hex
	$(IVERILOG) $(FLAGS) $(RESULT) -s $(TOP) $(DEBUG_FLAG) $(SOURCES)
	$(VVP) $(RESULT)

trace:
	gtkwave $(WAVE_FILE)



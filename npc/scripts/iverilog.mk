
IVERILOG=iverilog
VVP=vvp

SOURCES=$(shell find ../build -type f \( -name "*.v" -o -name "*.sv" \) | sort)

FLAGS=-g2012 -Wall -DNPC_SIM -o

RESULT= ../build/result/npc.vvp

TOP=top
       
HEX=ram_init.hex   

hex: $(IMG)
	$(MAKE) -C $(ELF_SOURCE) ARCH=$(ARCH) mainargs=$(MAINARGS) insert-arg
	@python3 ./scripts/bin2hex.py $(ELF_SOURCE)/build/$(PROG)-$(ARCH).bin $(HEX)

run_iverilog: hex
	$(IVERILOG) $(FLAGS) $(RESULT) -s $(TOP) $(WAVE_FLAGS) $(DEBUG_FLAG) $(SOURCES)
	$(VVP) $(RESULT)

clean:
	rm -f $(ELF) $(TXT) $(HEX) $(RESULT) ./wave.vcd


.PHONY: elf txt hex run_iverilog clean

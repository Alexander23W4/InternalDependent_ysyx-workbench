
SOURCES=

FLAGS=-g2012 -Wall -o

RESULT= ./result/npc.vvp

TOP=

WAVE_FILE=wave.vcd

run:
iverilog $(FLAGS) $(RESULT) --top $(TOP) $(SOURCES)
vvp $(RESULT)

trace:
gtkwave $(WAVE_FILE)

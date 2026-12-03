
PROJ_PATH = $(shell pwd)
SHELL := /bin/bash

SIM=0

IVERILOG_SYN=3
SYN_GEN_VECTOR_SIGNAL=0

ifeq ($(IVERILOG_SYN),0)
EXAMPLE_DIR=$(PROJ_PATH)/example
else ifeq ($(IVERILOG_SYN), 2)
EXAMPLE_DIR=$(PROJ_PATH)/example2
else ifeq ($(IVERILOG_SYN), 3)
EXAMPLE_DIR=$(PROJ_PATH)/example3
else
EXAMPLE_DIR=$(PROJ_PATH)/final_syn_rtl
endif


# 必须用 oss-cad-suite 的 yosys(>=0.48); 系统自带 0.9 不支持 dfflibmap -dont_use / clockgate
# 需要 yosys >= 0.48 (oss-cad-suite); 用 PATH 里的 yosys 即可
# 若系统自带的是 0.9, 请把 oss-cad-suite/bin 放到 PATH 前面, 或显式 make YOSYS=/path/to/yosys
YOSYS ?= $(shell command -v yosys || echo yosys)

O ?= $(PROJ_PATH)/result
DESIGN ?= ysyx_26040135
SDC_FILE ?= $(PROJ_PATH)/scripts/default.sdc
RTL_FILES ?= $(shell find $(EXAMPLE_DIR) -type f \( -name "*.v" -o -name "*.sv" \) | sort)
export CLK_FREQ_MHZ ?= 500
export CLK_PORT_NAME ?= clock
PDK ?= nangate45

RESULT_DIR = $(O)/$(DESIGN)-$(CLK_FREQ_MHZ)MHz
SCRIPT_DIR = $(PROJ_PATH)/scripts
NETLIST_SYN_V   = $(RESULT_DIR)/$(DESIGN).netlist.v
TIMING_RPT = $(RESULT_DIR)/$(DESIGN).rpt

init:
	bash -c "$$(wget -O - https://ysyx.oscc.cc/slides/resources/scripts/init-yosys-sta.sh)"
	mkdir -p pdk
	[ -d pdk/icsprout55 ] || (cd pdk && git clone -b ysyx --depth 1 git@github.com:openecos-projects/icsprout55-pdk.git icsprout55)

syn: $(NETLIST_SYN_V)
$(NETLIST_SYN_V): $(RTL_FILES) $(SCRIPT_DIR)/yosys.tcl
	mkdir -p $(@D)
	echo tcl $(SCRIPT_DIR)/yosys.tcl $(DESIGN) $(PDK) \"$(RTL_FILES)\" $@ | SYN_GEN_VECTOR_SIGNAL=$(SYN_GEN_VECTOR_SIGNAL) SIM=$(SIM) $(YOSYS) -g -l $(@D)/yosys.log -s -

sta: $(TIMING_RPT)
$(TIMING_RPT): $(SCRIPT_DIR)/sta.tcl $(SDC_FILE) $(NETLIST_SYN_V)
	set -o pipefail && ./bin/iEDA -script $^ $(DESIGN) $(PDK) 2>&1 | tee $(RESULT_DIR)/sta.log

clean:
	-rm -rf result/



USE_WALL=1

WARNING_IGNORE_FLAG=-Wno-UNUSEDSIGNAL -Wno-DECLFILENAME

ifeq ($(USE_WALL),0)
WARNING_IGNORE_FLAG+= -Wno-fatal
endif


STATIC_CHECK_FLAG=--lint-only
DEFAULT_FLAGS=-Wall -j --timescale "1ns/1ns" --no-timing --autoflush



SOURCES=$(shell find $(EXAMPLE_DIR) -type f \( -name "*.v" -o -name "*.sv" \) | sort)


VERSION ?=


record:
	@test -n "$(VERSION)" || { echo "用法: make record VERSION=<版本号>  (例如 VERSION=1.2.4)"; exit 1; }
	python3 $(SCRIPT_DIR)/record.py "$(VERSION)" \
		$(RESULT_DIR)/$(DESIGN).rpt \
		$(RESULT_DIR)/$(DESIGN).pwr \
		$(RESULT_DIR)/synth_stat.txt \
		$(RESULT_DIR)/$(DESIGN).netlist.v \
		$(RESULT_DIR)/$(DESIGN)_instance.pwr \
		$(PROJ_PATH)/syn_history.txt

static:
	verilator $(STATIC_CHECK_FLAG) --top-module ysyx_26040135 $(DEFAULT_FLAGS) $(WARNING_IGNORE_FLAG) $(SOURCES)


.PHONY: init syn sta clean static record




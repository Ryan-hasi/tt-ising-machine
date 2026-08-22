# SPDX-License-Identifier: Apache-2.0
#
# Wichtig: RING_*_DLY setzt die Gatterlaufzeiten fuer die Simulation.
# Ohne sie wuerden die Ringoszillatoren als kombinatorische Schleifen in
# derselben Zeitscheibe endlos kreisen und der Simulator bliebe haengen.
# Die Werte entsprechen typischen sky130_fd_sc_hd__*_2-Zellen.

SIM ?= icarus
TOPLEVEL_LANG ?= verilog
SRC_DIR = $(PWD)/../src
PROJECT_SOURCES = prim.v tuned_ring.v ising_core.v project.v

ifneq ($(GATES),yes)

SIM_BUILD = sim_build/rtl
VERILOG_SOURCES += $(addprefix $(SRC_DIR)/,$(PROJECT_SOURCES))
COMPILE_ARGS += -DSIM_RING_DELAY
COMPILE_ARGS += -DRING_INV_DLY=70 -DRING_NAND_DLY=85
COMPILE_ARGS += -DRING_MUX_DLY=110 -DRING_XOR_DLY=95

else

SIM_BUILD = sim_build/gl
COMPILE_ARGS += -DGL_TEST
COMPILE_ARGS += -DFUNCTIONAL
COMPILE_ARGS += -DUSE_POWER_PINS
COMPILE_ARGS += -DSIM
COMPILE_ARGS += -DUNIT_DELAY=\#1
VERILOG_SOURCES += $(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd/verilog/primitives.v
VERILOG_SOURCES += $(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd/verilog/sky130_fd_sc_hd.v
VERILOG_SOURCES += $(PWD)/gate_level_netlist.v

endif

VERILOG_SOURCES += $(PWD)/tb.v
TOPLEVEL = tb
MODULE = test

include $(shell cocotb-config --makefiles)/Makefile.sim

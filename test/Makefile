# SPDX-License-Identifier: Apache-2.0
#
# Wichtig: RING_*_DLY setzt die Gatterlaufzeiten fuer die Simulation.
# Ohne sie wuerden die Ringoszillatoren als kombinatorische Schleifen in
# derselben Zeitscheibe endlos kreisen und der Simulator bliebe haengen.
#
# Zum Gate-Level-Zweig (GATES=yes): der laeuft fuer diesen Entwurf
# grundsaetzlich nicht, und das ist keine Nachlaessigkeit. Die
# Funktionsmodelle von sg13g2 tragen ausschliesslich Nulllaufzeiten
# (specify-Bloecke mit 0.0). Ein Ringoszillator daraus ist eine
# kombinatorische Schleife ohne jede Verzoegerung -- der Simulator dreht in
# einer einzigen Zeitscheibe endlos. Kein Schalter aendert das; sky130 bot
# dafuer UNIT_DELAY, IHP hat kein Gegenstueck. Der Zweig bleibt hier auf
# die richtigen PDK-Pfade gesetzt, damit er nicht falsch aussieht, und der
# gl_test-Job ist in .github/workflows/gds.yaml abgeschaltet. Der Nachweis
# fuer den Ring kommt aus der RTL-Simulation mit kalibrierten Laufzeiten
# und aus dem separaten Gatter-Simulator in ising-chip/sim/.

SIM ?= icarus
TOPLEVEL_LANG ?= verilog
SRC_DIR = $(PWD)/../src
PROJECT_SOURCES = prim.v tuned_ring.v ising_core.v project.v

ifneq ($(GATES),yes)

# RTL-Simulation: Ringe bekommen echte Laufzeiten
SIM_BUILD = sim_build/rtl
VERILOG_SOURCES += $(addprefix $(SRC_DIR)/,$(PROJECT_SOURCES))
COMPILE_ARGS += -DSIM_RING_DELAY
COMPILE_ARGS += -DRING_INV_DLY=70 -DRING_NAND_DLY=85
COMPILE_ARGS += -DRING_MUX_DLY=110 -DRING_XOR_DLY=95

else

# Gate-Level: IHP SG13G2, nicht sky130 (siehe Kopfkommentar)
SIM_BUILD = sim_build/gl
COMPILE_ARGS += -DGL_TEST
COMPILE_ARGS += -DFUNCTIONAL
COMPILE_ARGS += -DSIM
VERILOG_SOURCES += $(PDK_ROOT)/ihp-sg13g2/libs.ref/sg13g2_io/verilog/sg13g2_io.v
VERILOG_SOURCES += $(PDK_ROOT)/ihp-sg13g2/libs.ref/sg13g2_stdcell/verilog/sg13g2_stdcell.v
VERILOG_SOURCES += $(PWD)/gate_level_netlist.v

endif

COMPILE_ARGS += -I$(SRC_DIR)

VERILOG_SOURCES += $(PWD)/tb.v
TOPLEVEL = tb
COCOTB_TEST_MODULES = test

include $(shell cocotb-config --makefiles)/Makefile.sim

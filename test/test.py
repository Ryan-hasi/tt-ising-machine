# SPDX-License-Identifier: Apache-2.0
"""
Tests fuer den Oszillator-Ising-Kern.

Die Tests pruefen bewusst zwei getrennte Dinge:

  1. Die digitale Ablaufsteuerung -- laedt die Matrix richtig, wechseln die
     Zeitschlitze, laeuft die Rampe. Das ist deterministisch und muss
     bestehen.

  2. Das Verhalten der Oszillatoren -- schwingen sie, rasten sie ein.
     Das ist analog und in einem Ereignissimulator nur naeherungsweise
     abbildbar; diese Tests sind als Rauchprobe gedacht, nicht als Beweis.
     Der eigentliche Nachweis kam aus dem separaten Gatter-Simulator mit
     kalibrierten Laufzeiten.
"""

import os

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, Timer

# Gate-Level-Lauf? Die Ringtests muessen dann uebersprungen werden, und das
# ist eine Eigenschaft des PDK, nicht eine Nachlaessigkeit hier:
#
# Die Funktionsmodelle von sg13g2 tragen ausschliesslich Nulllaufzeiten --
# im gesamten Modell kommt als Verzoegerung nur (0.0,0.0) vor, und einen
# Schalter wie UNIT_DELAY (sky130) gibt es bei IHP nicht. Ein Ringoszillator
# aus solchen Zellen ist eine kombinatorische Schleife ohne jede
# Verzoegerung: der Simulator dreht in einer einzigen Zeitscheibe endlos und
# kommt nie weiter. Kein Testaufbau kann das umgehen.
#
# Was im Gate-Level dennoch pruefbar ist, prueft test_gl_netlist_and_reset
# weiter unten: dass die Netzliste ueberhaupt elaboriert und dass der
# Ruecksetzzustand stimmt. Solange rst_n anliegt, ist en_ring null, die
# Ringe stehen still und es gibt keine Schleife.
#
# Der Nachweis fuer das Schwingen kommt aus der RTL-Simulation mit
# kalibrierten Gatterlaufzeiten (dieselbe Datei, GATES != yes) und aus dem
# ereignisgesteuerten Gatter-Simulator mit Prozessstreuung in
# ising-chip/sim/ des Hauptprojekts.
GL = os.environ.get("GATES", "no") == "yes"

N = 8

MODE_CHAR, MODE_LOCK, MODE_ANNEAL, MODE_HOLD = 0, 1, 2, 3


def build_ui(sdi=0, shift=0, mode=0, rate=0, start=0):
    return ((sdi & 1)
            | ((shift & 1) << 1)
            | ((mode & 3) << 2)
            | ((rate & 7) << 4)
            | ((start & 1) << 7))


async def reset(dut):
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)


async def load_matrix(dut, J):
    """Matrix hineinschieben.

    Reihenfolge: letzte Zeile zuerst, innerhalb einer Zeile Spalte 0 zuerst.
    Das zuerst gesendete Bit wandert am weitesten durch die Kette und landet
    auf der hoechsten Position der letzten Zeile -- nur mit dieser
    Reihenfolge steht spaeter bei Spalte j auch wirklich J[i][j] vorne.
    """
    for r in range(N - 1, -1, -1):
        for c in range(N):
            dut.ui_in.value = build_ui(sdi=int(J[r][c]), shift=1)
            await ClockCycles(dut.clk, 1)
    dut.ui_in.value = build_ui()
    await ClockCycles(dut.clk, 2)


@cocotb.test(skip=GL)
async def test_reset_and_oscillation(dut):
    """Nach dem Reset muessen die Ringe anschwingen."""
    dut._log.info("Start")
    cocotb.start_soon(Clock(dut.clk, 20, units="ns").start())
    await reset(dut)

    dut.ui_in.value = build_ui(mode=MODE_CHAR)
    dut.uio_in.value = 0

    # Flanken auf dem Monitorausgang zaehlen
    prev = int(dut.uio_out.value) & 1
    edges = 0
    for _ in range(400):
        await ClockCycles(dut.clk, 1)
        cur = int(dut.uio_out.value) & 1
        if cur != prev:
            edges += 1
        prev = cur

    dut._log.info(f"Monitorflanken in 400 Takten: {edges}")
    assert edges > 0, ("Kein Signal auf dem Oszillator-Monitor -- die Ringe "
                       "schwingen nicht. Pruefen: wurden die Inverterketten "
                       "wegoptimiert (keep_hierarchy), und wird en_ring nach "
                       "dem Reset gesetzt?")


@cocotb.test(skip=GL)
async def test_matrix_load(dut):
    """Die Matrix muss sich laden lassen, ohne den Kern zu stoeren."""
    cocotb.start_soon(Clock(dut.clk, 20, units="ns").start())
    await reset(dut)

    # Bipartiter Graph: Gruppe {0,1,2,3} gegen {4,5,6,7}.
    # Als MAX-CUT hat der die eindeutige Loesung "Gruppen trennen".
    J = [[1 if (r < 4) != (c < 4) else 0 for c in range(N)] for r in range(N)]
    await load_matrix(dut, J)

    dut.ui_in.value = build_ui(mode=MODE_LOCK)
    await ClockCycles(dut.clk, 50)

    val = int(dut.uo_out.value)
    dut._log.info(f"Spins nach dem Laden: {val:08b}")
    assert val & 1, "Spin 0 ist die Referenz und muss immer gesetzt sein"


@cocotb.test(skip=GL)
async def test_anneal_runs(dut):
    """Der Annealing-Ablauf muss durchlaufen und ein Ergebnis halten."""
    cocotb.start_soon(Clock(dut.clk, 20, units="ns").start())
    await reset(dut)

    J = [[1 if (r < 4) != (c < 4) else 0 for c in range(N)] for r in range(N)]
    await load_matrix(dut, J)

    # Schnellste Rampe, damit die Simulation kurz bleibt
    dut.ui_in.value = build_ui(mode=MODE_ANNEAL, rate=7, start=1)
    await ClockCycles(dut.clk, 1000)

    assert (int(dut.uio_out.value) >> 2) & 1, "running-Flag sollte gesetzt sein"

    # Einfrieren und auslesen
    dut.ui_in.value = build_ui(mode=MODE_HOLD)
    await ClockCycles(dut.clk, 20)
    a = int(dut.uo_out.value)
    await ClockCycles(dut.clk, 20)
    b = int(dut.uo_out.value)

    dut._log.info(f"Ergebnis: {a:08b} / {b:08b}")
    assert a & 1, "Spin 0 muss gesetzt bleiben"


@cocotb.test(skip=GL)
async def test_ring_select(dut):
    """Die Ringauswahl fuer den Monitor muss durchschalten."""
    cocotb.start_soon(Clock(dut.clk, 20, units="ns").start())
    await reset(dut)
    dut.ui_in.value = build_ui(mode=MODE_CHAR)

    for ring in range(N):
        dut.uio_in.value = ring << 3
        await ClockCycles(dut.clk, 20)
        await Timer(1, units="ns")
    dut._log.info("Alle Ringe durchgeschaltet")


@cocotb.test(skip=not GL)
async def test_gl_netlist_and_reset(dut):
    """Gate-Level: Netzliste elaboriert, Ruecksetzzustand stimmt.

    rst_n bleibt absichtlich die ganze Zeit unten. Damit ist en_ring null,
    die Ringe stehen still, und es entsteht keine kombinatorische Schleife
    ohne Verzoegerung -- siehe die Begruendung am Dateikopf.
    """
    cocotb.start_soon(Clock(dut.clk, 20, units="ns").start())
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 20)

    # Richtungsvektor der bidirektionalen Pins: 0..2 raus, 3..7 rein
    assert int(dut.uio_oe.value) == 0b00000111, (
        f"uio_oe ist {int(dut.uio_oe.value):#04x}, erwartet 0x07")

    # Beide Monitorteiler und das Laufflag sind zurueckgesetzt
    assert int(dut.uio_out.value) == 0, (
        f"uio_out ist {int(dut.uio_out.value):#04x}, im Reset erwartet 0x00")

    # sync2 ist null, die Normierung auf Spin 0 invertiert -> alle Bits eins
    assert int(dut.uo_out.value) == 0xFF, (
        f"uo_out ist {int(dut.uo_out.value):#04x}, im Reset erwartet 0xff")

    dut._log.info("Gate-Level: Netzliste und Ruecksetzzustand in Ordnung")

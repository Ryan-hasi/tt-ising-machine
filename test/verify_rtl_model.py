"""
Verifikation der Ablauflogik aus ising_core.v -- ohne Verilog-Simulator.

Der Gatter-Simulator hat den physikalischen Mechanismus bestaetigt
(Oszillation, Kopplung, Einrasten). Was er NICHT geprueft hat, ist die
digitale Ablaufsteuerung, die im Verilog neu dazugekommen ist:

  - das serielle Laden der Kopplungsmatrix ueber N verkettete Zeilen
  - die zyklische Rotation, die das jeweils benoetigte Matrixelement
    nach vorne bringt
  - der Zeitschlitzwechsel zwischen Binarisierung und Nachbarkopplung
  - LFSR und Annealing-Rampe

Genau hier stecken die Fehler, die ein Gatter-Simulator nicht findet und
die einen Chip nutzlos machen: wenn Spin i beim Koppeln gegen Spalte j das
Element J[i][k] mit k ungleich j sieht, loest der Chip ein anderes Problem
als das geladene -- und man merkt es an den Ergebnissen nie zweifelsfrei.

Dieses Modell bildet die Verilog-Register bitgenau nach.
"""

from __future__ import annotations

import numpy as np

N = 8


class CoreModel:
    """Bitgenaues Modell der Register aus ising_core.v."""

    def __init__(self) -> None:
        self.jrow = [0] * N          # je N Bit
        self.col = 0
        self.ramp = 0
        self.lfsr = 0xA5
        self.shil_slot = 0
        self.en_ring = 0

    # -- ein Takt, exakt wie der always-Block ---------------------------
    def tick(self, j_sdi=0, j_shift=0, run=0, hold=0, rate=0):
        # --- Matrixregister ---
        if j_shift:
            new = [0] * N
            new[0] = ((self.jrow[0] << 1) | (j_sdi & 1)) & ((1 << N) - 1)
            for r in range(1, N):
                carry = (self.jrow[r - 1] >> (N - 1)) & 1
                new[r] = ((self.jrow[r] << 1) | carry) & ((1 << N) - 1)
            self.jrow = new
        elif self.shil_slot:
            for r in range(N):
                top = (self.jrow[r] >> (N - 1)) & 1
                self.jrow[r] = ((self.jrow[r] << 1) | top) & ((1 << N) - 1)

        # --- Ablaufsteuerung ---
        self.en_ring = 1
        b = ((self.lfsr >> 7) ^ (self.lfsr >> 5)
             ^ (self.lfsr >> 4) ^ (self.lfsr >> 3)) & 1
        self.lfsr = ((self.lfsr << 1) | b) & 0xFF

        prev_shil = self.shil_slot
        self.shil_slot ^= 1
        if prev_shil:
            self.col = (self.col + 1) & 0x7

        if not run:
            self.ramp = 0
        elif (self.ramp >> 8) != 0xFF:
            self.ramp = min(self.ramp + (1 << rate), 0xFFFF)

    # -- kombinatorisch -------------------------------------------------
    @property
    def j_active(self):
        return [(self.jrow[r] >> (N - 1)) & 1 for r in range(N)]

    @property
    def thresh(self):
        return (self.ramp >> 8) & 0xFF

    def couple_gate(self, hold=0):
        return 1 if (hold or self.lfsr < self.thresh) else 0


# ---------------------------------------------------------------------------
def load_matrix(m: CoreModel, J: np.ndarray) -> None:
    """Schiebt die Matrix hinein -- so, wie es die Firmware tun wird.

    Die Zeilen sind zu einer Kette verbunden: Zeile 0 wird von aussen
    gefuellt und schiebt in Zeile 1 weiter. Damit muss zuerst die LETZTE
    Zeile gesendet werden, und innerhalb einer Zeile das hoechste Bit
    zuerst.
    """
    # Das zuerst gesendete Bit wandert am weitesten und landet auf der
    # hoechsten Position der LETZTEN Zeile. Also: letzte Zeile zuerst,
    # und innerhalb einer Zeile Spalte 0 zuerst -- damit spaeter
    # jrow[r][MSB] genau J[r][0] ist.
    bits = []
    for r in range(N - 1, -1, -1):
        for c in range(N):
            bits.append(int(J[r, c]))
    for b in bits:
        m.tick(j_sdi=b, j_shift=1)


def test_load_and_rotate() -> bool:
    """Sieht Spin i beim Koppeln gegen Spalte j wirklich J[i][j]?"""
    rng = np.random.default_rng(1)
    J = (rng.random((N, N)) < 0.5).astype(np.int8)
    np.fill_diagonal(J, 0)
    J = np.triu(J) + np.triu(J, 1).T          # symmetrisch, wie physikalisch noetig

    m = CoreModel()
    load_matrix(m, J)

    print("  Geladene Matrix (Zeile 0 oben):")
    for r in range(N):
        print("    " + "".join(str(int(x)) for x in J[r]))

    print("\n  Was der Kern bei jeder Spalte sieht:")
    print(f"    {'Spalte':>7}  {'j_active':>10}  {'erwartet':>10}   Status")

    ok = True
    seen = []
    # Ueber genug Takte laufen, um alle Spalten einmal zu durchlaufen
    for _ in range(64):
        before_col = m.col
        act = m.j_active
        seen.append((before_col, tuple(act)))
        m.tick(run=1, rate=1)

    # Fuer jede Spalte den zuerst beobachteten Zustand pruefen
    checked = set()
    for col, act in seen:
        if col in checked:
            continue
        checked.add(col)
        want = tuple(int(J[r, col]) for r in range(N))
        good = (tuple(act) == want)
        ok &= good
        print(f"    {col:>7}  {''.join(map(str,act)):>10}  "
              f"{''.join(map(str,want)):>10}   {'ok' if good else 'FALSCH'}")
        if len(checked) == N:
            break
    return ok


def test_slot_alternation() -> bool:
    """Wechseln sich Binarisierung und Nachbarkopplung sauber ab,
    und rueckt die Spalte genau einmal je Paar weiter?"""
    m = CoreModel()
    seq = []
    for _ in range(64):
        seq.append((m.shil_slot, m.col))
        m.tick(run=1, rate=1)

    # Uebergaenge betrachten
    changes = [(a, b) for a, b in zip(seq, seq[1:]) if a != b]
    shil_flips = sum(1 for a, b in changes if a[0] != b[0])
    col_steps = sum(1 for a, b in changes if a[1] != b[1])

    print(f"    Zeitschlitz-Wechsel : {shil_flips}")
    print(f"    Spaltenschritte     : {col_steps}")
    print(f"    Verhaeltnis         : {shil_flips/max(col_steps,1):.2f}  (erwartet 2.00)")
    return abs(shil_flips / max(col_steps, 1) - 2.0) < 0.15


def test_lfsr() -> bool:
    """Der LFSR muss die volle Periode 255 durchlaufen -- sonst ist das
    Annealing-Rauschen periodisch und das System laeuft in einen Zyklus."""
    m = CoreModel()
    seen = set()
    for _ in range(600):
        seen.add(m.lfsr)
        m.tick()
    print(f"    verschiedene Zustaende: {len(seen)}  (erwartet 255)")
    print(f"    Null im Zyklus        : {'ja (FEHLER)' if 0 in seen else 'nein'}")
    return len(seen) == 255 and 0 not in seen


def test_ramp() -> bool:
    """Rampe muss monoton steigen, saettigen und bei run=0 zurueckgehen."""
    m = CoreModel()
    vals = []
    for _ in range(3000):
        m.tick(run=1, rate=7)
        vals.append(m.thresh)
    mono = all(b >= a for a, b in zip(vals, vals[1:]))
    sat = vals[-1] == 255
    m.tick(run=0)
    reset_ok = m.thresh == 0
    print(f"    monoton steigend : {mono}")
    print(f"    saettigt bei 255 : {sat}")
    print(f"    Reset bei run=0  : {reset_ok}")
    return mono and sat and reset_ok


def main() -> None:
    print("=" * 70)
    print("VERIFIKATION der Ablauflogik aus ising_core.v")
    print("=" * 70)

    results = {}

    print("\n[1] Matrix laden und rotieren")
    print("-" * 70)
    results["Matrix"] = test_load_and_rotate()

    print("\n[2] Zeitschlitze")
    print("-" * 70)
    results["Zeitschlitze"] = test_slot_alternation()

    print("\n[3] LFSR")
    print("-" * 70)
    results["LFSR"] = test_lfsr()

    print("\n[4] Annealing-Rampe")
    print("-" * 70)
    results["Rampe"] = test_ramp()

    print("\n" + "=" * 70)
    for k, v in results.items():
        print(f"  {k:<16} {'BESTANDEN' if v else 'FEHLGESCHLAGEN'}")
    print("=" * 70)
    print("Gesamt:", "ALLES BESTANDEN" if all(results.values())
          else "FEHLER GEFUNDEN -- Verilog korrigieren")


if __name__ == "__main__":
    main()

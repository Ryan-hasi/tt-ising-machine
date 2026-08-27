/*
 * Primitive fuer den Ising-Kern.
 *
 * Jedes Gatter liegt in einem eigenen Modul mit (* keep_hierarchy *).
 * Das ist der entscheidende Punkt des ganzen Entwurfs: Yosys wuerde eine
 * Kette aus Invertern sonst zu einem einzigen Inverter oder Puffer
 * zusammenfalten, und der Ringoszillator waere weg, bevor er je existiert
 * hat. keep_hierarchy zerlegt die Kette in atomare Bloecke -- der Optimierer
 * sieht nie zwei aufeinanderfolgende Inverter gleichzeitig.
 *
 * (* keep *) auf den Netzen reicht dafuer NICHT. Das verhindert nur, dass
 * die Netze verschwinden, nicht dass die Logik dazwischen kollabiert.
 *
 * Dieser Weg ist auf Tiny Tapeout mehrfach in Silizium bewiesen (u.a.
 * urish/tt09-giant-ring-oscillator mit 3853 Invertern) und braucht keine
 * einzige Aenderung an der Standardkonfiguration.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

/*
 * Zeitbasis: zwingend erforderlich, nicht Kosmetik.
 *
 * Die Verzoegerungen unten stehen in Pikosekunden -- 70 ps je Inverter,
 * 16 Stufen, also rund 2,35 ns Umlaufzeit und 425 MHz. Ohne eigene
 * `timescale in DIESER Datei nimmt Icarus seine Vorgabe von 1 s, und aus
 * `#70` werden 70 SEKUNDEN. Der Ring schaltet dann innerhalb der wenigen
 * Mikrosekunden Simulationszeit kein einziges Mal um, jedes Ringnetz
 * bleibt auf X, und das X wandert durch den gesamten Kern.
 *
 * Eine `timescale in tb.v allein genuegt nicht: die Direktive gilt ab
 * ihrer Stelle in der Uebersetzungsreihenfolge, und tb.v wird zuletzt
 * uebersetzt. Icarus warnt darueber nur beilaeufig mit "Found both default
 * and explicit timescale based delays".
 */
`timescale 1ps / 1ps

`default_nettype none

/* verilator lint_off DECLFILENAME */

(* keep_hierarchy *)
module ring_inv (input wire a, output wire y);
`ifdef SIM_RING_DELAY
  assign #(`RING_INV_DLY) y = ~a;
`else
  assign y = ~a;
`endif
endmodule

(* keep_hierarchy *)
module ring_nand (input wire a, input wire b, output wire y);
`ifdef SIM_RING_DELAY
  assign #(`RING_NAND_DLY) y = ~(a & b);
`else
  assign y = ~(a & b);
`endif
endmodule

(* keep_hierarchy *)
module ring_mux (input wire a0, input wire a1, input wire s, output wire y);
`ifdef SIM_RING_DELAY
  assign #(`RING_MUX_DLY) y = s ? a1 : a0;
`else
  assign y = s ? a1 : a0;
`endif
endmodule

(* keep_hierarchy *)
module ring_xor (input wire a, input wire b, output wire y);
`ifdef SIM_RING_DELAY
  assign #(`RING_XOR_DLY) y = a ^ b;
`else
  assign y = a ^ b;
`endif
endmodule

/* verilator lint_on DECLFILENAME */

`default_nettype wire

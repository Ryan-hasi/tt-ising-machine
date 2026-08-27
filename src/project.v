/*
 * tt_um_hasi_ising -- Oszillator-Ising-Optimierer
 *
 * Acht Ringoszillatoren, die durch gegenseitige Phasenkopplung ein
 * MAX-CUT-Problem loesen. Die Antwort steht nicht in einem Register,
 * sondern in den Phasenlagen der Oszillatoren.
 *
 * Betriebsarten
 * -------------
 * Der Chip hat drei Modi, und das ist eine bewusste Absicherung: bei einem
 * ersten Entwurf mit unerprobter Dynamik entscheidet die Frage "was, wenn
 * es im Silizium nicht funktioniert" ueber alles. Modus 0 und 1 liefern
 * auch dann verwertbare Messdaten, wenn Modus 2 nicht konvergiert.
 *
 *   0  CHAR   Alle Ringe laufen frei. Ein waehlbarer Ring geht geteilt
 *             durch 256 auf einen Pin, ebenso die 2f-Referenz. Damit
 *             lassen sich Frequenz, Prozessstreuung sowie Temperatur- und
 *             Spannungsgang der Ringe in 130-nm-Silizium vermessen.
 *
 *   1  LOCK   Kopplung dauerhaft aktiv, ohne Annealing-Rampe. Zeigt
 *             direkt, ob die Ringe aufeinander einrasten -- der
 *             Kernmechanismus, isoliert von der Ablaufsteuerung.
 *
 *   2  ANNEAL Vollstaendiger Betrieb: Rampe hochfahren, dann auslesen.
 *
 *   3  HOLD   Kopplung eingefroren, zum stabilen Auslesen nach dem Lauf.
 *
 * Pinbelegung
 * -----------
 *   ui_in[0]    Datenbit der Kopplungsmatrix (seriell)
 *   ui_in[1]    Schiebetakt-Freigabe fuer die Matrix
 *   ui_in[3:2]  Betriebsart
 *   ui_in[6:4]  Rampengeschwindigkeit (0 = angehalten)
 *   ui_in[7]    Start / Lauf
 *
 *   uo_out[7:0] Spinzustand, auf Spin 0 normiert -- die Antwort
 *
 *   uio_out[0]  gewaehlter Ring, geteilt durch 256
 *   uio_out[1]  Referenz doppelter Frequenz, geteilt durch 256
 *   uio_out[2]  laeuft
 *   uio_in[5:3] Auswahl, welcher Ring auf den Monitor geht
 *
 * Ablauf einer Rechnung
 * ---------------------
 *   1. Reset
 *   2. 64 Bit Kopplungsmatrix hineinschieben (zeilenweise, symmetrisch)
 *   3. Modus 2, Start setzen, rund 1000 Takte warten
 *   4. Modus 3, uo_out lesen
 *   5. Fuer bessere Trefferquote: 3 bis 5 mal wiederholen und die Loesung
 *      mit der niedrigsten Energie nehmen. In der Simulation stieg die
 *      Trefferquote dadurch von 30 auf 70 Prozent, und ein Neustart kostet
 *      nur rund eine Mikrosekunde.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

`timescale 1ps / 1ps

`default_nettype none

module tt_um_hasi_ising (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);

  localparam integer N = 8;

  wire       j_sdi   = ui_in[0];
  wire       j_shift = ui_in[1];
  wire [1:0] mode    = ui_in[3:2];
  wire [2:0] rate    = ui_in[6:4];
  wire       start   = ui_in[7];

  wire [2:0] ring_sel = uio_in[5:3];

  wire run  = start & (mode == 2'd2);
  wire hold = (mode == 2'd1) | (mode == 2'd3);

  wire [N-1:0] spin;
  wire         osc_mon, shil_mon;

  ising_core #(.N(N), .STAGES(16), .TRIM(4)) u_core (
      .clk      (clk),
      .rst_n    (rst_n),
      .j_sdi    (j_sdi),
      .j_shift  (j_shift),
      .run      (run),
      .hold     (hold),
      .rate     (rate),
      .ring_sel (ring_sel),
      .spin     (spin),
      .osc_mon  (osc_mon),
      .shil_mon (shil_mon)
  );

  assign uo_out  = spin;
  assign uio_out = {5'b00000, run, shil_mon, osc_mon};
  assign uio_oe  = 8'b00000111;

  // ---------------------------------------------------------------------
  // Chip-Art: das Hasi-Logo, geaetzt in TopMetal1
  // ---------------------------------------------------------------------
  // Reine Geometrie ohne elektrische Funktion. Das Makro traegt keinen
  // einzigen Anschluss; es steht hier nur, damit die Platzierung weiss,
  // dass in seiner Flaeche keine Standardzelle stehen darf.
  //
  // Warum das nichts kostet: der Bericht des ersten Durchlaufs weist fuer
  // TopMetal1 und TopMetal2 jeweils 0 um Leitungslaenge aus -- die
  // Verdrahtung dieses Entwurfs endet auf Metal4. Das Logo liegt also auf
  // einer Lage, auf der kein Signal verlaeuft, und kann keinen Pfad
  // verlaengern. Der Kern belegte 21,8 % der Kernflaeche; das Makro nimmt
  // rund ein Fuenftel davon weg und laesst immer noch reichlich Platz.
  //
  // Das Stromnetz liegt allerdings auf derselben Lage. Es wird im
  // Logobereich ueber PDN_OBSTRUCTIONS in src/config.json ausgespart --
  // ohne das wuerde das Logo benachbarte Streifen verbinden, und zwischen
  // zwei benachbarten Streifen liegen VDD und VSS.
  //
  // (* keep *) ist Pflicht: ein Modul ohne Anschluesse wirft die Synthese
  // sonst als tote Logik weg, und das Logo waere still verschwunden.
  (* keep *) hasi_logo u_logo ();

  // ena wird von der Multiplexer-Ebene getrieben und hier nicht gebraucht
  wire _unused = &{ena, uio_in[2:0], uio_in[7:6], 1'b0};

endmodule

// Vom Platzierer aus dem GDS/LEF in macros/ eingesetzt, siehe MACROS in
// src/config.json. Fuer die Synthese ist es eine leere Huelle.
(* blackbox *) (* keep *)
module hasi_logo ();
endmodule

`default_nettype wire

/*
 * Ising-Kern: N gekoppelte Ringoszillatoren, die ein Optimierungsproblem
 * durch Relaxation loesen.
 *
 * Die Kopplung wirkt auf die UMLAUFZEIT, nicht auf den Signalwert. Ein
 * Phasendetektor vergleicht den eigenen Quadraturabgriff mit der Phase des
 * ausgewaehlten Nachbarn und schaltet darueber den Trimzweig des eigenen
 * Rings. Der Ring bleibt dabei durchgehend geschlossen und schwingt weiter
 * -- er wird nur minimal schneller oder langsamer und zieht sich dadurch in
 * die gewuenschte Phasenlage.
 *
 * Drei Dinge daran sind nicht offensichtlich und wurden in der Simulation
 * teuer erkauft:
 *
 * 1. Der Detektor vergleicht die eigene QUADRATUR (90 Grad) mit der
 *    Nachbarphase, nicht Phase gegen Phase. Ein XOR-Phasendetektor hat sein
 *    Gleichgewicht dort, wo sein mittleres Ausgangssignal die Haelfte
 *    betraegt, also bei 90 Grad Versatz. Der Quadraturabgriff verschiebt
 *    dieses Gleichgewicht auf 0 Grad -- erst damit zieht die Kopplung in
 *    Gleichphase statt in Quadratur.
 *
 * 2. Fuer die Phasenbinarisierung (SHIL) gilt dasselbe eine Oktave hoeher:
 *    verglichen wird gegen ein um STAGES/8 versetztes Signal doppelter
 *    Frequenz. Ohne diesen Versatz rastet das System bei 45 Grad ein --
 *    genau der Phasenlage, die SHIL verbieten soll.
 *
 * 3. Das Umschalten des Trimzweigs wird mit dem eigenen Quadraturabgriff
 *    getaktet. Wuerde mitten in einer Flanke umgeschaltet, unterschieden
 *    sich kurzer und langer Zweig in diesem Moment, der Mux erzeugte eine
 *    zusaetzliche Flanke, und die liefe als zweite Front im Ring um: der
 *    Ring springt in einen Modus hoeherer Ordnung. Gemessen wurden dann
 *    1120 bis 2360 MHz statt 430 MHz.
 *
 * Nachbarwahl laeuft zyklisch (Spalte 0, 1, 2, ...). Das erspart einen
 * Barrel-Shifter: die Zeilen der Kopplungsmatrix rotieren synchron mit,
 * sodass das benoetigte Element immer vorne steht.
 *
 * Kopplungsmatrix: ein Bit je Element, J in {0, -1}. Das ist MAX-CUT, die
 * Standard-Problemklasse fuer Ising-Maschinen. Zwei Bit je Element haetten
 * das Kachelbudget gesprengt.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

`timescale 1ps / 1ps

`default_nettype none

module ising_core #(
    parameter integer N      = 8,
    parameter integer STAGES = 16,
    parameter integer TRIM   = 4
) (
    input  wire             clk,
    input  wire             rst_n,

    input  wire             j_sdi,      // Kopplungsmatrix seriell laden
    input  wire             j_shift,    // N*N Bit, zeilenweise

    input  wire             run,        // 1 = Annealing laeuft
    input  wire             hold,       // 1 = Kopplung dauerhaft an
    input  wire [2:0]       rate,       // Rampengeschwindigkeit
    input  wire [2:0]       ring_sel,   // welcher Ring auf den Monitor

    output wire [N-1:0]     spin,       // die Antwort
    output wire             osc_mon,    // gewaehlter Ring, geteilt durch 256
    output wire             shil_mon    // Referenz 2f, geteilt durch 256
);

  localparam integer SELW = (N <= 2) ? 1 : (N <= 4) ? 2 : 3;
  localparam integer Q    = STAGES/4;     // 90 Grad
  localparam integer E8   = STAGES/8;     // 45 Grad

  genvar i;
  integer r;

  // ---------------------------------------------------------------------
  // Ablaufsteuerung -- zuerst, weil die Matrix ihren Takt daher bezieht
  // ---------------------------------------------------------------------
  reg  [15:0] ramp;
  reg  [7:0]  lfsr;
  reg         shil_slot;
  reg         en_ring;
  reg  [SELW-1:0] col;

  // Jeder Takt ist ein Zeitschlitz. Bei den bis zu 66 MHz, die Tiny
  // Tapeout zulaesst, entspricht ein Schlitz rund sechs Oszillator-
  // perioden -- die Groessenordnung, in der die Kopplung wirkt.
  wire [7:0] thresh = ramp[15:8];
  wire couple_gate  = hold | (lfsr < thresh);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      col       <= {SELW{1'b0}};
      ramp      <= 16'd0;
      lfsr      <= 8'hA5;
      shil_slot <= 1'b0;
      en_ring   <= 1'b0;
    end else begin
      // Ringe erst nach dem Reset freigeben. Aus dem gesperrten Zustand
      // heraus startet genau eine Signalfront -- der Ring laeuft im
      // Grundmodus statt in einem Vielfachen davon.
      en_ring  <= 1'b1;

      // 8-Bit-Fibonacci-LFSR als Rauschquelle des Annealings
      lfsr     <= {lfsr[6:0], lfsr[7] ^ lfsr[5] ^ lfsr[4] ^ lfsr[3]};

      // Zeitschlitze wechseln zwischen Binarisierung und Nachbarkopplung
      shil_slot <= ~shil_slot;
      if (shil_slot) col <= col + 1'b1;

      // Rampe: rate wirkt als Schiebeweite, nicht als Summand. Damit
      // ueberstreicht der Einstellbereich 8 us bis 1 ms Annealing-Dauer
      // statt nur einen Faktor sieben.
      if (!run) ramp <= 16'd0;
      else if (~&ramp[15:8]) ramp <= ramp + (16'd1 << rate);
    end
  end

  // ---------------------------------------------------------------------
  // Kopplungsmatrix: N Zeilen zu je N Bit, zyklisch rotierend
  // ---------------------------------------------------------------------
  reg [N-1:0] jrow [0:N-1];

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (r = 0; r < N; r = r + 1) jrow[r] <= {N{1'b0}};
    end else if (j_shift) begin
      // Alle Zeilen als eine Kette: N*N Bit seriell hineinschieben
      jrow[0] <= {jrow[0][N-2:0], j_sdi};
      for (r = 1; r < N; r = r + 1)
        jrow[r] <= {jrow[r][N-2:0], jrow[r-1][N-1]};
    end else if (shil_slot) begin
      // Weiterrotieren, damit das Element der naechsten Spalte vorne steht.
      // Zyklisch: die Matrix geht dabei nicht verloren.
      for (r = 0; r < N; r = r + 1)
        jrow[r] <= {jrow[r][N-2:0], jrow[r][N-1]};
    end
  end

  wire [N-1:0] j_active;
  generate
    for (i = 0; i < N; i = i + 1) begin : g_jact
      assign j_active[i] = jrow[i][N-1];
    end
  endgenerate

  // ---------------------------------------------------------------------
  // Ringe
  // ---------------------------------------------------------------------
  wire [STAGES-1:0] tap  [0:N-1];
  wire [STAGES-1:0] rtap;
  wire [N-1:0]      slow;
  wire [N-1:0]      phase, quad, own2f;

  generate
    for (i = 0; i < N; i = i + 1) begin : g_ring
      tuned_ring #(.STAGES(STAGES), .TRIM(TRIM)) u_r (
          .en   (en_ring),
          .slow (slow[i]),
          .tap  (tap[i])
      );
      assign phase[i] = tap[i][0];
      assign quad[i]  = tap[i][Q];

      // Eigenes Signal doppelter Frequenz, um 45 Grad der Grundwelle
      // versetzt -- siehe Kopfkommentar, Punkt 2.
      ring_xor u_2f (.a(tap[i][E8]), .b(tap[i][E8+Q]), .y(own2f[i]));
    end
  endgenerate

  // Referenzring haelt den halben Trim dauerhaft geschlossen und liegt
  // damit in der MITTE des Regelbereichs der Spins. Laege er am schnellen
  // Ende, koennte kein Spin je zu ihm aufschliessen -- ein Spin kann
  // gegenueber nominal nur langsamer werden, nie schneller.
  tuned_ring #(.STAGES(STAGES), .TRIM(TRIM/2)) u_ref (
      .en   (en_ring),
      .slow (1'b1),
      .tap  (rtap)
  );

  // Referenz doppelter Frequenz. XOR ueber Phase und Quadratur trifft die
  // doppelte Frequenz exakt und folgt dem Ring ueber Prozess, Spannung und
  // Temperatur -- anders als ein eigener Ring halber Stufenzahl, der nur
  // ungefaehr trifft, weil NAND und MUX sich nicht mithalbieren.
  wire shil_ref;
  ring_xor u_shil (.a(rtap[0]), .b(rtap[Q]), .y(shil_ref));

  // ---------------------------------------------------------------------
  // Nachbarphase: ein einziger Muxbaum fuer alle Spins, weil in einem
  // Zeitschlitz alle gegen dieselbe Spalte koppeln.
  // ---------------------------------------------------------------------
  reg nb_phase;
  always @(*) begin : sel_nb
    integer m;
    nb_phase = phase[0];
    for (m = 0; m < N; m = m + 1)
      if (m[SELW-1:0] == col) nb_phase = phase[m];
  end

  // J ist durchgehend negativ (MAX-CUT): cross-node coupling, die
  // Nachbarphase wird invertiert, damit Gegenphase bevorzugt wird.
  wire nb_pol;
  ring_inv u_pol (.a(nb_phase), .y(nb_pol));

  // ---------------------------------------------------------------------
  // Kopplung je Spin
  // ---------------------------------------------------------------------
  generate
    for (i = 0; i < N; i = i + 1) begin : g_couple
      wire self = (col == i[SELW-1:0]);
      wire cen  = couple_gate & (shil_slot | (j_active[i] & ~self));

      wire ref_sig, own_sig, perr;
      ring_mux u_ms (.a0(nb_pol),  .a1(shil_ref), .s(shil_slot), .y(ref_sig));
      ring_mux u_mo (.a0(quad[i]), .a1(own2f[i]), .s(shil_slot), .y(own_sig));
      ring_xor u_pd (.a(own_sig),  .b(ref_sig),                  .y(perr));

      wire raw = perr & cen;

      // Glitchfreies Umschalten: getaktet mit dem eigenen Quadraturabgriff,
      // also in der Mitte des stabilen Fensters zwischen zwei Flanken.
      // Reset noetig: ohne ihn steht slow_q beim Start auf X, der Mux gibt
      // X weiter und der komplette Ring bleibt undefiniert -- er schwingt
      // dann weder in der Simulation noch nachweisbar im Gate-Level-Modell.
      // Ruecksetzwert 0 = schneller Zweig, also nominale Frequenz.
      reg slow_q;
      always @(posedge quad[i] or negedge rst_n) begin
        if (!rst_n) slow_q <= 1'b0;
        else        slow_q <= raw;
      end
      assign slow[i] = slow_q;
    end
  endgenerate

  // ---------------------------------------------------------------------
  // Auslesung: Quadratur-Abtastung gegen den Referenzring
  // ---------------------------------------------------------------------
  reg [N-1:0] sample, sync1, sync2;

  always @(posedge rtap[Q] or negedge rst_n) begin
    if (!rst_n) sample <= {N{1'b0}};
    else        sample <= phase;
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sync1 <= {N{1'b0}};
      sync2 <= {N{1'b0}};
    end else begin
      sync1 <= sample;
      sync2 <= sync1;
    end
  end

  // Auf Spin 0 normieren: das Ising-Modell kennt nur relative Phasen.
  // Ein Zustand und sein Spiegelbild sind dieselbe Loesung.
  assign spin = ~(sync2 ^ {N{sync2[0]}});

  // ---------------------------------------------------------------------
  // Monitorausgaenge fuer die Charakterisierung
  // ---------------------------------------------------------------------
  reg  sel_ring;
  always @(*) begin : sel_mon
    integer m2;
    sel_ring = phase[0];
    for (m2 = 0; m2 < N; m2 = m2 + 1)
      if (m2[SELW-1:0] == ring_sel[SELW-1:0]) sel_ring = phase[m2];
  end

  reg [7:0] div_osc, div_shil;

  always @(posedge sel_ring or negedge rst_n) begin
    if (!rst_n) div_osc <= 8'd0;
    else        div_osc <= div_osc + 8'd1;
  end

  always @(posedge shil_ref or negedge rst_n) begin
    if (!rst_n) div_shil <= 8'd0;
    else        div_shil <= div_shil + 8'd1;
  end

  assign osc_mon  = div_osc[7];
  assign shil_mon = div_shil[7];

endmodule

`default_nettype wire

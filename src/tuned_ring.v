/*
 * Ein Spin: Ringoszillator mit im Betrieb umschaltbarer Umlaufzeit.
 *
 * Aufbau:
 *
 *     +--> NAND(en) --+--> MUX --> INV --> ... --> INV --+
 *     |               |     ^                            |
 *     |               |     |                            |
 *     |               +-> INV -> INV --+                 |
 *     |                    (Trimzweig)                   |
 *     +--------------------------------------------------+
 *
 * Der MUX waehlt zwischen dem direkten Pfad (schnell) und dem Umweg ueber
 * zwei zusaetzliche Inverter (langsam). Zwei Inverter, damit die Zahl der
 * Inversionen im Ring gerade bleibt und die Schwingbedingung unveraendert
 * ist -- der Ring schwingt in beiden Stellungen, nur unterschiedlich
 * schnell. Das ist die gesamte Kopplungswirkung: ein paar Prozent
 * Frequenzhub, mehr braucht es nicht, um Phasen zu ziehen.
 *
 * Wichtig: STAGES muss GERADE sein. Dann ist die Zahl der Inversionen im
 * Ring ungerade (NAND + STAGES-2 Inverter) und der Ring schwingt.
 *
 * Der Enable-Eingang ist nicht nur Komfort. Ein Ring, der aus dem
 * gesperrten Zustand freigegeben wird, startet mit genau einer Signalfront
 * und damit im Grundmodus. Wird er dagegen aus einem beliebigen Zustand
 * heraus gestartet, laufen mehrere Fronten gleichzeitig um und der Ring
 * schwingt dauerhaft auf einem Vielfachen seiner Grundfrequenz -- in der
 * Simulation gemessen: 1490 MHz statt 426 MHz.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

`timescale 1ps / 1ps

`default_nettype none

module tuned_ring #(
    parameter integer STAGES = 16,      // gerade, >= 8
    parameter integer TRIM   = 2        // gerade
) (
    input  wire                 en,     // 0 = gesperrt (definierter Ruhezustand)
    input  wire                 slow,   // 1 = langer Pfad, Ring wird langsamer
    output wire [STAGES-1:0]    tap     // alle Stufenausgaenge
);

  wire [STAGES-1:0] n;
  wire [TRIM:0]     t;

  // Stufe 0: NAND wirkt gleichzeitig als Enable und als Inverter
  ring_nand u_en (.a(n[STAGES-1]), .b(en), .y(n[0]));

  // Trimzweig: TRIM zusaetzliche Inverter, die uebersprungen werden koennen
  assign t[0] = n[0];
  genvar k;
  generate
    for (k = 0; k < TRIM; k = k + 1) begin : g_trim
      ring_inv u_t (.a(t[k]), .y(t[k+1]));
    end
  endgenerate

  // Stufe 1: Umschalter zwischen direktem Pfad und Trimzweig
  ring_mux u_sel (.a0(n[0]), .a1(t[TRIM]), .s(slow), .y(n[1]));

  // Stufen 2 .. STAGES-1
  genvar i;
  generate
    for (i = 2; i < STAGES; i = i + 1) begin : g_inv
      ring_inv u_i (.a(n[i-1]), .y(n[i]));
    end
  endgenerate

  assign tap = n;

endmodule

`default_nettype wire

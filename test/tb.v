/*
 * Testbench-Huelle fuer cocotb.
 *
 * Hinweis zur Simulation: Der Kern besteht aus Ringoszillatoren, also aus
 * kombinatorischen Schleifen. Ohne Laufzeiten wuerde ein RTL-Simulator
 * darin unendlich oft in derselben Zeitscheibe kreisen und haengen bleiben.
 * Deshalb bekommen die Primitive unter `SIM_RING_DELAY` echte Verzoegerungen
 * (siehe prim.v). Fuer die Synthese sind diese Zweige unsichtbar.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none
`timescale 1ps / 1ps

module tb ();

  // Tiefe 1: nur die Anschluesse von tb selbst. Die Ringe schwingen mit
  // 425 MHz, ein vollstaendiger Mitschnitt ueber 25 us waere millionenfach
  // gross und bremste die Simulation erheblich. Wer die Ringnetze sehen
  // will, setzt hier 0 ein.
  initial begin
    $dumpfile("tb.vcd");
    $dumpvars(1, tb);
    #1;
  end

  reg        clk   = 0;
  reg        rst_n = 0;
  reg        ena   = 1;
  reg  [7:0] ui_in = 0;
  reg  [7:0] uio_in = 0;
  wire [7:0] uo_out;
  wire [7:0] uio_out;
  wire [7:0] uio_oe;

  // Keine VPWR/VGND-Anschluesse: die Netzliste von ihp-sg13g2 wird ohne
  // USE_POWER_PINS erzeugt und kennt sie nicht. (Bei sky130 waere es
  // andersherum -- daher stand das hier urspruenglich.)
  tt_um_hasi_ising user_project (
      .ui_in  (ui_in),
      .uo_out (uo_out),
      .uio_in (uio_in),
      .uio_out(uio_out),
      .uio_oe (uio_oe),
      .ena    (ena),
      .clk    (clk),
      .rst_n  (rst_n)
  );

endmodule

`ifdef GL_TEST
// Das Logo ist reine Geometrie und hat kein Verilog-Modell. Die
// Gate-Level-Netzliste instanziiert es trotzdem, also braucht die
// Simulation eine leere Huelle -- sonst bricht die Elaboration mit
// "Unknown module type: hasi_logo" ab.
module hasi_logo ();
endmodule
`endif

`default_nettype wire

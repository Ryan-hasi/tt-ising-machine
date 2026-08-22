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

  initial begin
    $dumpfile("tb.vcd");
    $dumpvars(0, tb);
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

`ifdef GL_TEST
  wire VPWR = 1'b1;
  wire VGND = 1'b0;
`endif

  tt_um_hasi_ising user_project (
`ifdef GL_TEST
      .VPWR   (VPWR),
      .VGND   (VGND),
`endif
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

`default_nettype wire

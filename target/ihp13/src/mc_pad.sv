// Copyright 2023 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Authors:
// - Paul Scheffler <paulsc@iis.ee.ethz.ch>
//
// Pad wrappers on IHP's public sg13g2_io library (change public-io-ring,
// design D1). The library has no pull resistors: pins that need a pull get it
// on the board (docs/pnr-pipeline.md, "Pad ring and board pulls"). The supply
// pins (vdd, vss, iovdd, iovss) are left open here; P&R connects them globally
// and through the pad ring's abutment.

/* verilator lint_off PINMISSING */  // supply pins are open by design (above)
/* verilator lint_off DECLFILENAME */
// One file holds every pad wrapper, so no module matches the file name.
// verilog_lint: waive-start module-filename

module mc_pad_in (
  inout  logic pad_io,
  output logic d_o
);
  (* keep *)(* dont_touch = "true" *)
  sg13g2_IOPadIn i_pad (
    .pad ( pad_io ),
    .p2c ( d_o )
  );

endmodule

module mc_pad_io (
  inout  logic pad_io,
  input  logic d_i,
  output logic d_o,
  input  logic oe_i
);
  (* keep *)(* dont_touch = "true" *)
  sg13g2_IOPadInOut16mA i_pad (
    .pad    ( pad_io ),
    .c2p    ( d_i ),
    .p2c    ( d_o ),
    .c2p_en ( oe_i )  // active-high, unlike the pre-release cell's OEN
  );

endmodule

module mc_pad_vddco;
  (* keep *)(* dont_touch = "true" *)
  sg13g2_IOPadVdd i_pad ();

endmodule

module mc_pad_gndco;
  (* keep *)(* dont_touch = "true" *)
  sg13g2_IOPadVss i_pad ();

endmodule

module mc_pad_vddio;
  (* keep *)(* dont_touch = "true" *)
  sg13g2_IOPadIOVdd i_pad ();

endmodule

module mc_pad_gndio;
  (* keep *)(* dont_touch = "true" *)
  sg13g2_IOPadIOVss i_pad ();

endmodule

// verilog_lint: waive-stop module-filename
/* verilator lint_on DECLFILENAME */
/* verilator lint_on PINMISSING */


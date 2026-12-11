// Copyright 2026 the newt project authors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// Chip-level harness for the Verilator lane (change public-io-ring): the same
// C++-facing ports as `newt_verilator_top`, so `newt_tb.cpp` drives it
// unchanged, but the DUT is the padded `iguana_chip`, with the IHP `sg13g2_io`
// pad models, instead of `iguana_soc`. It stands in for the board: the C++
// driver's clock, reset, RTC and JTAG drive their pins, UART TX and JTAG TDO are
// read back from theirs, and every pin that needs a board pull gets one
// (docs/pnr-pipeline.md, "Pad ring and board pulls"). The boot-mode pins are
// left to their pull-downs, which selects boot mode 0 (SPM preload), so the
// pulls are exercised, not just declared. Everything else is left open.
// Built with NO_HYPERBUS like the SoC-level harness: `iguana_soc` keeps its
// Hyperbus ports and ties them off inside, so the Hyperbus pads see idle
// signals and no HyperRAM model is needed.
//
//   make ig-sim-verilator-chip [BINARY=...]

module newt_verilator_chip_top (
  input  logic clk_i,
  input  logic rst_ni,
  input  logic rtc_i,

  input  logic jtag_tck_i,
  input  logic jtag_trst_ni,
  input  logic jtag_tms_i,
  input  logic jtag_tdi_i,
  output logic jtag_tdo_o,

  output logic uart_tx_o
);

  // Pins the board drives or reads
  wire clk, rst_n, rtc, jtag_tck, jtag_trst_n, jtag_tms, jtag_tdi, jtag_tdo;
  wire uart_tx, uart_rx;
  assign clk         = clk_i;
  assign rst_n       = rst_ni;
  assign rtc         = rtc_i;
  assign jtag_tck    = jtag_tck_i;
  assign jtag_trst_n = jtag_trst_ni;
  assign jtag_tms    = jtag_tms_i;
  assign jtag_tdi    = jtag_tdi_i;
  assign jtag_tdo_o  = jtag_tdo;
  assign uart_tx_o   = uart_tx;

  // Pins with only a board pull (sg13g2_io has none on chip)
  wire boot_mode_0, boot_mode_1, usb_clk, i2c_sda, i2c_scl, spih_csb_0, spih_csb_1;
  pulldown ( boot_mode_0 );
  pulldown ( boot_mode_1 );
  pulldown ( usb_clk     );
  pulldown ( jtag_tdo    );
  pullup   ( uart_tx     );
  pullup   ( uart_rx     );
  pullup   ( i2c_sda     );
  pullup   ( i2c_scl     );
  pullup   ( spih_csb_0  );
  pullup   ( spih_csb_1  );

  // Open pins
  wire spih_sck;
  wire [3:0]  spih_sd;
  wire [11:0] gpio;
  wire slink_clk_o;
  wire [3:0] slink_o;
  wire [9:0] vga;
  wire hyper_reset_n, hyper_cs_0_n, hyper_cs_1_n, hyper_ck, hyper_ck_n, hyper_rwds;
  wire [7:0] hyper_dq;

  iguana_chip i_chip (
    .clk_i          ( clk          ),
    .rst_ni         ( rst_n        ),
    .boot_mode_0_i  ( boot_mode_0  ),
    .boot_mode_1_i  ( boot_mode_1  ),
    .rtc_i          ( rtc          ),
    .jtag_tck_i     ( jtag_tck     ),
    .jtag_trst_ni   ( jtag_trst_n  ),
    .jtag_tms_i     ( jtag_tms     ),
    .jtag_tdi_i     ( jtag_tdi     ),
    .jtag_tdo_o     ( jtag_tdo     ),
    .uart_tx_o      ( uart_tx      ),
    .uart_rx_i      ( uart_rx      ),
    .i2c_sda_io     ( i2c_sda      ),
    .i2c_scl_io     ( i2c_scl      ),
    .spih_sck_o     ( spih_sck     ),
    .spih_csb_0_o   ( spih_csb_0   ),
    .spih_csb_1_o   ( spih_csb_1   ),
    .spih_sd_0_io   ( spih_sd[0]   ),
    .spih_sd_1_io   ( spih_sd[1]   ),
    .spih_sd_2_io   ( spih_sd[2]   ),
    .spih_sd_3_io   ( spih_sd[3]   ),
    .usb_clk_i      ( usb_clk      ),
    .gpio_0_io      ( gpio[0]      ),
    .gpio_1_io      ( gpio[1]      ),
    .gpio_2_io      ( gpio[2]      ),
    .gpio_3_io      ( gpio[3]      ),
    .gpio_4_io      ( gpio[4]      ),
    .gpio_5_io      ( gpio[5]      ),
    .gpio_6_io      ( gpio[6]      ),
    .gpio_7_io      ( gpio[7]      ),
    .gpio_8_io      ( gpio[8]      ),
    .gpio_9_io      ( gpio[9]      ),
    .gpio_10_io     ( gpio[10]     ),
    .gpio_11_io     ( gpio[11]     ),
    .slink_clk_i    ( 1'b0         ),
    .slink_0_i      ( 1'b0         ),
    .slink_1_i      ( 1'b0         ),
    .slink_2_i      ( 1'b0         ),
    .slink_3_i      ( 1'b0         ),
    .slink_clk_o    ( slink_clk_o  ),
    .slink_0_o      ( slink_o[0]   ),
    .slink_1_o      ( slink_o[1]   ),
    .slink_2_o      ( slink_o[2]   ),
    .slink_3_o      ( slink_o[3]   ),
    .vga_hsync_o    ( vga[0]       ),
    .vga_vsync_o    ( vga[1]       ),
    .vga_red_0_o    ( vga[2]       ),
    .vga_red_1_o    ( vga[3]       ),
    .vga_red_2_o    ( vga[4]       ),
    .vga_green_0_o  ( vga[5]       ),
    .vga_green_1_o  ( vga[6]       ),
    .vga_green_2_o  ( vga[7]       ),
    .vga_blue_0_o   ( vga[8]       ),
    .vga_blue_1_o   ( vga[9]       ),
    .hyper_reset_no ( hyper_reset_n ),
    .hyper_cs_0_no  ( hyper_cs_0_n ),
    .hyper_cs_1_no  ( hyper_cs_1_n ),
    .hyper_ck_o     ( hyper_ck     ),
    .hyper_ck_no    ( hyper_ck_n   ),
    .hyper_rwds_io  ( hyper_rwds   ),
    .hyper_dq_0_io  ( hyper_dq[0]  ),
    .hyper_dq_1_io  ( hyper_dq[1]  ),
    .hyper_dq_2_io  ( hyper_dq[2]  ),
    .hyper_dq_3_io  ( hyper_dq[3]  ),
    .hyper_dq_4_io  ( hyper_dq[4]  ),
    .hyper_dq_5_io  ( hyper_dq[5]  ),
    .hyper_dq_6_io  ( hyper_dq[6]  ),
    .hyper_dq_7_io  ( hyper_dq[7]  )
  );

endmodule

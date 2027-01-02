// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Pixel PLL generation
//
// Instantiate the output clock resources used by the supported HDMI profiles. PLL lock and reset
// release are separate conditions: a locked clock still needs synchronous reset release for
// downstream state.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// One adaptive PLL; PAL/NTSC differ in raster totals, not reference source.

module video_pixel_clocks # (parameter DIAGNOSTIC_CLOCK = 0) (
    input wire refclk, reset, clock_enable, select_ntsc,
    input wire mgmt_read, mgmt_write, input wire [5: 0] mgmt_address,
    input wire [31: 0] mgmt_writedata, output wire [31: 0] mgmt_readdata,
    output wire mgmt_waitrequest, output wire pixel_clk, locked
    );
    wire pal_clk, half_clk;
    wire [63: 0] to_pll, from_pll;
    video_fractional_pll # (.DIAGNOSTIC_CLOCK (DIAGNOSTIC_CLOCK)) pal_pll (.refclk,.rst (reset),.outclk_0 (pal_clk),
    .outclk_1 (half_clk),.locked,
    .reconfig_to_pll (to_pll),.reconfig_from_pll (from_pll));
    pix_clk_pll_reconfig reconfig (.mgmt_clk (refclk),.mgmt_reset (reset),
    .mgmt_read,.mgmt_write,.mgmt_address,.mgmt_writedata,.mgmt_readdata,.mgmt_waitrequest,
    .reconfig_to_pll (to_pll),.reconfig_from_pll (from_pll));
    video_clock_gate clock_mux (.pal_clk,.ntsc_clk (half_clk),.reset,.clock_enable,
    .select_ntsc,.pixel_clk);
endmodule

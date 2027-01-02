// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Glitch-free clock gate
//
// Capture the enable at the inactive clock phase before gating the waveform. Changing a gate
// directly on an active edge could produce a short pulse that clocks only part of the pixel
// pipeline.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Break-before-make clock selection. The controller holds enable low for
// >=16 reference cycles before and after changing select_ntsc. Each branch
// synchronizes its enable on falling clock edges, then ORs the gated clocks.
// The merged clock is promoted to a global network by the board assignment.

module video_clock_gate (
    input wire pal_clk, ntsc_clk, reset, clock_enable, select_ntsc,
    output wire pixel_clk
    );
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *)
    reg [1: 0] pal_enable, ntsc_enable;

    always @ (negedge pal_clk or posedge reset)
    if (reset) pal_enable <= 0;
    else pal_enable <= { pal_enable [0], clock_enable && ! select_ntsc };

    always @ (negedge ntsc_clk or posedge reset)
    if (reset) ntsc_enable <= 0;
    else ntsc_enable <= { ntsc_enable [0], clock_enable && select_ntsc };
    assign pixel_clk = (pal_clk && pal_enable [1]) || (ntsc_clk && ntsc_enable [1]);
endmodule

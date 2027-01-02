// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// ECS capture frontend
//
// This wrapper keeps sampling, field tagging, packet packing and recovery in the memory-clock
// domain. The framebuffer protocol observes the complete sampled raster, including command
// pixels outside the visible Amiga viewport. The regular capture stream instead carries only the
// qualified display pixels. A recovery restarts the capture state rather than changing the phase
// of the HDMI clock.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Validated ACP8 sampler + packetizer, with the original FIFO capacity.

module legacy_frontend (input wire clk, reset_n, enabled, clear,
    input wire [2: 0] mode_flags, input wire [11: 0] rgb_in,
    input wire hs_in, vs_in, cdac_in, pixelsw_in,
    output wire [191: 0] packet, output wire valid, input wire ready,
    output wire [351: 0] diagnostics,
    output wire [23: 0] isevision_fb_rgb, output wire isevision_fb_hs, isevision_fb_vs, isevision_fb_ce,
    isevision_fb_clock_good);
    wire [23: 0] rgb;
    wire transparent, blank, hs, vs, frame_start, sample_ce, clock_good, field_pal;
    assign isevision_fb_rgb = rgb;
    assign isevision_fb_hs = hs;
    assign isevision_fb_vs = vs;
    assign isevision_fb_ce = sample_ce && clock_good;
    assign isevision_fb_clock_good = clock_good;
    wire [31: 0] phase_status, rejected_fields, episodes, recoveries, streak;
    wire [319: 0] diag_status;
    wire [191: 0] cap_packet, tagged_packet;
    wire cap_valid, cap_ready;
    legacy_picture_inputs capture_inputs (.clk,.reset_n,.rgb_in,.hs_in,.vs_in,.cdac_in,.pixelsw_in,.transparent,
    .pal_in (mode_flags [2]),.field_pal,.sample_ce,.rgb,.blank,.hs,.vs,.frame_start,.clock_good,.phase_status);
    legacy_capture_packets # (.USE_FRAME_PULSE (1)) capture (.clk,.reset_n,.enabled (enabled && clock_good),
    .sample_ce,.frame_start,.diag_clear (clear),.diag_status,.rgb,.transparent,.blank,
    .hsync_n (hs),.vsync_n (vs),.mode_flags ({ field_pal, mode_flags [1: 0] }),
    .packet (cap_packet),.valid (cap_valid),.ready (cap_ready),.width_event (),.width_detail (),.rejected_fields);
    legacy_field_tags # (.SWAP_FIELDS (0),.PAL_SWAP_FIELDS (0)) tags (.clk,.reset_n,
    .hsync_n (hs),.vsync_n (vs),.packet (cap_packet),.tagged_packet);
    capture_recovery_monitor recovery (.clk,.reset_n,.clear,.rejected_fields,
    .valid (cap_valid),.ready (cap_ready),.packet (cap_packet),.episodes,.recoveries,.streak);
    capture_fifo fifo (.reset_n,.write_clk (clk),.read_clk (clk),.write_data (tagged_packet),
    .write_valid (cap_valid),.write_ready (cap_ready),.read_data (packet),.read_valid (valid),.read_ready (ready));
    assign diagnostics = { diag_status [319: 128], recoveries, episodes, diag_status [63: 0], rejected_fields };
endmodule

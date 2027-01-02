// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// ECS payload window qualification
//
// Advance raster position only for sampled source pixels. A validated marker establishes the row
// origin, then the configured window determines which samples are payload. The retained origin
// is allowed only for explicitly padded tail rows; normal image rows still require their own
// marker.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

`ifndef ECS_ISEVISION_FB_PROTOCOL_FRAMING_SV
`define ECS_ISEVISION_FB_PROTOCOL_FRAMING_SV
// Control-relative windows with runtime geometry, latched once per control field.
// The timing service must qualify origins and byte pairing from raw video.
// This module neither discovers image dimensions nor interprets CoPro addresses.
// row_base is a linear 371-stride helper, not a substitute for the native counter.

module ecs_isevision_fb_protocol_framing # (parameter AUTO_HORIZONTAL = 0, PAD_IMAGE_TAIL = 0) (
    // Optional acquired line reference. Offset is explicitly calibrated sampling
    // alignment, not an inferred application width or a native DDR byte offset.
    input wire line_sync, input wire [15: 0] sync_offset,
    output reg [31: 0] sync_misses,
    input wire timing_verified,
    input wire [15: 0] register_x, image_x, image_first_row,
    input wire [8: 0] image_rows, image_bytes, input wire [16: 0] image_base,
    output wire [8: 0] sampled_bytes,
    input wire sample_ce, clk, reset_n, hs, vs, control_valid, input wire [19: 0] control_word,
    output wire frame_start, window_start, window_end, symbol_valid, framing_verified,
    output wire image_window, output wire [1: 0] register_row,
    output wire [16: 0] row_base,
    output reg [31: 0] windows, short_windows
    );
    reg old_hs, old_vs, qualified, active;
    reg [15: 0] x, relative_row;
    reg [19: 0] command;
    reg [10: 0] age, span_clocks;
    reg [16: 0] image_address;
    wire hfall = sample_ce && old_hs && ! hs, vfall = sample_ce && old_vs && ! vs;
    reg profile_ok, line_locked, have_origin;
    reg [15: 0] acquired_origin, held_sync_offset;
    reg [15: 0] register_origin, image_origin, first_image_row;
    reg [8: 0] rows, bytes;
    wire configuration_ok = timing_verified && (AUTO_HORIZONTAL ? (sync_offset > 1 && sync_offset < 128):
    (register_x > 0 && register_x < 600 && image_x > 0 && image_x < 600)) && image_first_row > 3 && image_first_row < 1024 &&
    image_rows > 0 && image_rows <= 290 && image_bytes > 0 && image_bytes <= 384;
    assign sampled_bytes = bytes;
    wire reg_line = qualified && command [4] && relative_row >= 1 && relative_row <= (command [5] ? 2: 3);
    wire img_line = qualified && (| command [17: 12]) && relative_row >= first_image_row && relative_row < first_image_row + rows;
    wire [15: 0] origin = AUTO_HORIZONTAL ? acquired_origin: reg_line ? register_origin: image_origin;
    wire line_candidate = reg_line || img_line;
    // The qualified game profile pads its absent bottom rows; no wire payload
    // is accepted there. Reuse a previously acquired image-row origin only.
    wire padded_tail = PAD_IMAGE_TAIL != 0 && img_line && rows > PAD_IMAGE_TAIL && relative_row >= first_image_row + rows - PAD_IMAGE_TAIL;
    assign framing_verified = profile_ok;
    assign frame_start = vfall;
    assign window_start = sample_ce && profile_ok && qualified && (! AUTO_HORIZONTAL || line_locked || (padded_tail && have_origin)) && ! active && ! hfall && ! vfall && ! control_valid && hs && line_candidate && x == origin - 1'b1;
    assign window_end = sample_ce && active && (hfall || vfall || age == span_clocks);
    assign symbol_valid = sample_ce && active && ! hfall && ! vfall && ! control_valid && age < span_clocks && ! age [0];
    assign image_window = ! reg_line;
    assign register_row = relative_row [1: 0];
    assign row_base = image_address;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            have_origin <= 0;
            line_locked <= 0;
            acquired_origin <= 0;
            held_sync_offset <= 0;
            sync_misses <= 0;
            profile_ok <= 0;
            register_origin <= 0;
            image_origin <= 0;
            first_image_row <= 0;
            rows <= 0;
            bytes <= 0;
            old_hs <= 1;
            old_vs <= 1;
            qualified <= 0;
            active <= 0;
            x <= 0;
            relative_row <= 0;
            command <= 0;
            age <= 0;
            span_clocks <= 0;
            image_address <= 0;
            windows <= 0;
            short_windows <= 0;
        end
        else begin
            if (sample_ce) begin
                old_hs <= hs;
                old_vs <= vs;
            end
            if (line_sync && AUTO_HORIZONTAL) begin
                line_locked <= 1;
                acquired_origin <= x + held_sync_offset;
                if (img_line) have_origin <= 1;
            end
            if (sample_ce && x != 65535) x <= x + 1'b1;
            if (sample_ce && active) begin
                age <= age + 1'b1;
                if (window_end) begin
                    active <= 0;
                    if ((hfall || vfall) && age < span_clocks) short_windows <= short_windows + 1'b1;
                end
            end
            if (window_start) begin
                active <= 1;
                age <= 0;
                windows <= windows + 1'b1;
                span_clocks <= reg_line ? ((! command [5] && relative_row == 3) ? 1296: 1408): 4 * bytes;
            end
            if (hfall) begin
                if (AUTO_HORIZONTAL && qualified && profile_ok && line_candidate && ! line_locked && ! (padded_tail && have_origin)) sync_misses <= sync_misses + 1'b1;
                line_locked <= 0;
                x <= 0;
                active <= 0;
                if (qualified && relative_row != 65535) relative_row <= relative_row + 1'b1;
                if (img_line) image_address <= image_address + 17'd371;
            end
            if (control_valid) begin
                have_origin <= 0;
                line_locked <= 0;
                held_sync_offset <= sync_offset;
                profile_ok <= configuration_ok;
                register_origin <= register_x;
                image_origin <= image_x;
                first_image_row <= image_first_row;
                rows <= image_rows;
                bytes <= image_bytes;
                qualified <= configuration_ok;
                relative_row <= 0;
                command <= control_word;
                active <= 0;
                image_address <= image_base;
            end
            if (vfall) begin
                have_origin <= 0;
                line_locked <= 0;
                qualified <= 0;
                relative_row <= 0;
                active <= 0;
            end
        end
    end
endmodule
`endif

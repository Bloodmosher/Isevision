// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// HDMI raster timing
//
// Generate pixel coordinates, data enable and synchronization for the selected output profile.
// Blanking is part of the output raster even when no source image is visible. Every downstream
// overlay must preserve the timing pipeline latency.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Experimental Isevision framebuffer build: registered axis-zero flags preserve frame_start timing.
// Active-first counters. Configure while enable=0 for at least three clocks, then restart.
// Horizontal total must be at least two pixels.
// All inputs in pixel-clock domain. Output is progressive; interlace is deinterlaced.

module video_timing (
    input logic pixel_clk, reset_n, enable,
    input logic [11: 0] h_active, h_front, h_sync, h_back,
    input logic [11: 0] v_active, v_front, v_sync, v_back,
    output logic [11: 0] x, y,
    output logic de, hsync, vsync, frame_start
    );
    wire [12: 0] v_total = { 1'b0, v_active } + v_front + v_sync + v_back;
    // Precompute horizontal endpoints outside the live counter path. The
    // top keeps output muted while the synchronized profile settles.
    (* preserve *) logic [12: 0] h_last, hs_start, hs_end;

    always_ff @ (posedge pixel_clk or negedge reset_n) begin
        if (! reset_n) begin
            h_last <= 0;
            hs_start <= 0;
            hs_end <= 0;
        end
        else begin
            // Reuse the registered sync end: profile decode and line-end
            // arithmetic must not span the same pixel-clock path.
            h_last <= hs_end + { 1'b0, h_back } - 13'd1;
            hs_start <= { 1'b0, h_active } + h_front;
            hs_end <= hs_start + { 1'b0, h_sync };
        end
    end
    // y is constant for a whole line. Register its terminal comparison so
    // the line-end update does not route a wide equality into every y bit.
    // It settles by the second pixel, well before all supported line ends.
    (* preserve *) logic y_is_last;

    always_ff @ (posedge pixel_clk or negedge reset_n) begin
        if (! reset_n) y_is_last <= 0;
        else y_is_last <= (y == v_total - 1);
    end
    assign de = enable && x < h_active && y < v_active;
    assign hsync = enable && x >= hs_start && x < hs_end;
    assign vsync = enable && y >= v_active + v_front && y < v_active + v_front + v_sync;
    reg x_zero, y_zero;
    assign frame_start = enable && x_zero && y_zero;

    always_ff @ (posedge pixel_clk or negedge reset_n) begin
        if (! reset_n) begin
            x_zero <= 1;
            y_zero <= 1;
        end
        else if (! enable) begin
            x_zero <= 1;
            y_zero <= 1;
        end
        else begin
            x_zero <= (x == h_last) || (x == 12'hfff);
            if (x == h_last) y_zero <= y_is_last || (y == 12'hfff);
        end
    end

    always_ff @ (posedge pixel_clk or negedge reset_n) begin
        if (! reset_n) begin
            x <= 0;
            y <= 0;
        end
        else if (! enable) begin
            x <= 0;
            y <= 0;
        end
        else if (x == h_last) begin
            x <= 0;
            if (y_is_last) y <= 0;
            else y <= y + 1;
        end else x <= x + 1;
    end
endmodule

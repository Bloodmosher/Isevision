// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Sample-enabled marker acquisition
//
// Marker qualification counts valid source samples rather than memory clocks. A quiet interval
// precedes the blue-LSB marker. Position advances only with sample_ce, preserving the same
// raster coordinates despite gaps between sampled pixels.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Preferred horizontal synchronization from manual section 11.9: the first
// blue-LSB low-to-high transition after horizontal blanking. Qualification uses
// raw RGB, never scaled pixels. This detects a line reference, not artwork size.

module ecs_isevision_fb_protocol_line_sync (
    input wire sample_ce, clk, reset_n, hs, vs, input wire [23: 0] rgb,
    output wire sync_event, output wire [15: 0] sync_x,
    output reg [31: 0] acquired
    );
    reg old_hs, old_vs, old_blue, used;
    reg [6: 0] quiet;
    reg [15: 0] x;
    wire hfall = old_hs && ! hs, vfall = old_vs && ! vs;
    assign sync_event = sample_ce && reset_n && hs && ! hfall && ! vfall && ! used && ! old_blue && rgb [4] && quiet == 64;
    assign sync_x = x;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            old_hs <= 1;
            old_vs <= 1;
            old_blue <= 0;
            used <= 0;
            quiet <= 0;
            x <= 0;
            acquired <= 0;
        end
        else if (sample_ce) begin
            old_hs <= hs;
            old_vs <= vs;
            old_blue <= rgb [4];
            if (x != 65535) x <= x + 1'b1;
            if (! hs || rgb [4]) quiet <= 0;
            else if (quiet < 64) quiet <= quiet + 1'b1;
            if (sync_event) begin
                used <= 1;
                acquired <= acquired + 1'b1;
            end
            if (hfall || vfall) begin
                used <= 0;
                quiet <= 0;
                x <= 0;
                old_blue <= 0;
            end
        end
    end
endmodule

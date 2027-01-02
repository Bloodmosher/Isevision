// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Carrier pin mapping
//
// Translate the DE10 header vector into named RGB, clock and sync signals. This is the
// electrical mapping shared with the fabricated carrier board. Changing bit order here changes
// colors or timing even if the design still compiles.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Pin mapping preserved from the 2021 A4000 prototype.
// Verify board wiring and input-clock phase before connecting hardware.

module amiga_rgb_map (
    input wire [35: 0] gpio,
    output wire [23: 0] rgb,
    output wire c280, hsync_n, vsync_n, blank
    );
    assign rgb = {
    gpio [28], gpio [15], gpio [16], gpio [17], gpio [9], gpio [8], gpio [34], gpio [35],
    gpio [31], gpio [12], gpio [13], gpio [14], gpio [4], gpio [5], gpio [7], gpio [6],
    gpio [30], gpio [10], gpio [11], gpio [33], gpio [0], gpio [1], gpio [2], gpio [3]
    };
    assign c280 = gpio [32];
    assign hsync_n = gpio [26];
    assign vsync_n = gpio [24];
    assign blank = gpio [22];
endmodule

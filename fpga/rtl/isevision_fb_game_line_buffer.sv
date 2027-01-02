// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Framebuffer line storage
//
// Cache fetched pixels so the HDMI path can read at pixel rate without making a DDR request for
// every output pixel. The writer and reader coordinate through completed-row ownership; a
// partially filled row is not a valid cache entry.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Independent clocks; mailbox completion transfers whole-bank ownership.

module isevision_fb_game_line_buffer # (parameter PIXEL_BITS = 25) (input wire mem_clk, write_enable,
    input wire [10: 0] write_address, input wire [PIXEL_BITS - 1: 0] write_data,
    input wire pixel_clk, input wire [10: 0] read_address, output reg [PIXEL_BITS - 1: 0] read_data);
    (* ramstyle = "M10K" *) reg [PIXEL_BITS - 1: 0] storage [0: 2047];

    always @ (posedge mem_clk) if (write_enable) storage [write_address] <= write_data;

    always @ (posedge pixel_clk) read_data <= storage [read_address];
endmodule

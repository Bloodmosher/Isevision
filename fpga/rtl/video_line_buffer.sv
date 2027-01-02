// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Scanout line cache
//
// Store a completed DDR row for pixel-clock consumption. The interface separates write
// address/data from the scanout read address. RAM latency is part of the surrounding pipeline
// and must be preserved when changing inference style.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Two 2048-pixel banks, four XRGB pixels per memory word.
// Request/ack ownership prevents reading a bank while it is being written.

module video_line_buffer (
    input wire mem_clk, write_enable, input wire [9: 0] write_address,
    input wire [127: 0] write_data,
    input wire pixel_clk, input wire [9: 0] read_address, output reg [127: 0] read_data
    );
    (* ramstyle = "M10K" *) reg [127: 0] storage [0: 1023];

    always @ (posedge mem_clk) if (write_enable) storage [write_address] <= write_data;

    always @ (posedge pixel_clk) read_data <= storage [read_address];
endmodule

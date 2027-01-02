// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Bloom neighborhood storage
//
// Retain neighboring raster rows for the spatial filter. RAM read latency determines when a
// neighborhood is complete. The filter must use matching horizontal positions from each stored
// row.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

module bloom_line_buffer_pair (input wire mem_clk, write_enable, input wire [9: 0] write_address,
    input wire [95: 0] write_data, input wire pixel_clk, input wire [9: 0] read_address,
    output reg [95: 0] read_data, next_data);
    (* ramstyle = "M10K" *) reg [95: 0] a [0: 1023], b [0: 1023];
    wire [9: 0] next_address = { read_address [9], read_address [8: 0] + 9'd1 };

    always @ (posedge mem_clk) if (write_enable) begin
        a [write_address] <= write_data;
        b [write_address] <= write_data;
    end

    always @ (posedge pixel_clk) begin
        read_data <= a [read_address];
        next_data <= b [next_address];
    end
endmodule

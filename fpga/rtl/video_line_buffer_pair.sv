// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Adjacent-line cache
//
// Provide paired line storage to keep the display pipeline supplied while another row is
// fetched. Ownership and completion select which contents are safe to display; a RAM write does
// not itself publish the entire line.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Duplicate read storage for the next word; DDR traffic is unchanged.
// Both copies receive every write, so cached line reuse remains coherent.

module video_line_buffer_pair (
    input wire mem_clk, write_enable, input wire [9: 0] write_address,
    input wire [127: 0] write_data,
    input wire pixel_clk, input wire [9: 0] read_address,
    output wire [127: 0] read_data, next_data
    );
    wire [8: 0] next_word = read_address [8: 0] + 9'd1;
    wire [9: 0] next_address = { read_address [9], next_word };
    video_line_buffer current_word (.mem_clk,.write_enable,.write_address,.write_data,
    .pixel_clk,.read_address,.read_data);
    video_line_buffer following_word (.mem_clk,.write_enable,.write_address,.write_data,
    .pixel_clk,.read_address (next_address),.read_data (next_data));
endmodule

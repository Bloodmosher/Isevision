// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Legacy-compatible framebuffer raster
//
// Interpret per-row display metadata and address progression for the established game-compatible
// display path. The framebuffer raster is independent of the HDMI raster; source coordinates and
// display policy connect the two.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Isevision framebuffer pair-address sequencer. Call line_start once per CoPro entry and
// line_end once per raster row, including blank rows. pair_step advances one
// lores position (two hires samples). No memory timing assumptions are made.
// Wrap semantics intentionally follow the pinned WinUAE reference: remember
// wrap column for subsequent rows, switch FIELD there, and add its one-byte bias.
// AUTO FIELD behavior beyond this game profile remains unverified.

module isevision_fb_karate_raster (
    input wire clk, reset_n, clear, frame_start, line_start, line_end, pair_step,
    input wire [7: 0] copro, input wire [16: 0] address_load, input wire loaded_field,
    output wire [20: 0] red_address, green_address, blue_address,
    output wire [20: 0] red_next_address, green_next_address, blue_next_address,
    output reg [7: 0] line_copro, output wire [16: 0] line_base,
    output wire field_selected
    );
    reg [16: 0] next_base, offset;
    reg field_bit, bias;
    reg [11: 0] column, wrap_column;
    reg wrap_valid;
    assign line_base = next_base;
    assign field_selected = field_bit;
    wire [3: 0] segment = (line_copro [2] ? 4'd6: 4'd0) + (field_bit ? 4'd3: 4'd0);
    wire [3: 0] next_segment = (line_copro [2] ? 4'd0: 4'd6) + (field_bit ? 4'd3: 4'd0);
    // Carry is preserved, matching the reference's segment-relative +1 bias.
    wire [20: 0] position = { 4'd0, offset } + { 20'd0, bias };
    assign red_address = { segment, 17'd0 } + position;
    assign green_address = red_address + 21'h20000;
    assign blue_address = red_address + 21'h40000;
    assign red_next_address = { next_segment, 17'd0 } + position;
    assign green_next_address = red_next_address + 21'h20000;
    assign blue_next_address = red_next_address + 21'h40000;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            next_base <= 0;
            offset <= 0;
            field_bit <= 0;
            bias <= 0;
            column <= 0;
            wrap_column <= 0;
            wrap_valid <= 0;
            line_copro <= 0;
        end else if (clear || frame_start) begin
            next_base <= 0;
            offset <= 0;
            field_bit <= 0;
            bias <= 0;
            column <= 0;
            wrap_column <= 0;
            wrap_valid <= 0;
            line_copro <= 0;
        end else if (line_start) begin
            line_copro <= copro;
            field_bit <= loaded_field;
            bias <= 0;
            column <= 0;
            offset <= copro [7] ? next_base: address_load;
            if (! copro [7]) next_base <= address_load;
        end else if (line_end) next_base <= next_base + 17'd371;
        else if (pair_step) begin
            offset <= offset + 1'b1;
            column <= column + 1'b1;
            if (offset == 17'h1ffff || (wrap_valid && column == wrap_column)) begin
                field_bit <= ! field_bit;
                bias <= 1;
            end
            if (offset == 17'h1ffff) begin
                wrap_column <= column;
                wrap_valid <= 1;
            end
        end
    end
endmodule

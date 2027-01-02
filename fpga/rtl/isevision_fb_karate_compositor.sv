// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Amiga/framebuffer composition
//
// Choose foreground, background and shadow contributions according to display policy and the
// aligned transparency signal. Color values alone are not a reliable substitute for PIXELSW. All
// selection controls must refer to the same pixel as the color inputs.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Three independent 256x8 palette maps; game modes 0 (mapped RGB) and
// 1 (bypass). Writes are normalized, validated register transactions.
// Input amiga_transparent MUST be color-zero/genlock metadata aligned with RGB,
// not an RGB-black comparison. Invalid metadata forces Amiga passthrough for
// mixed modes that need it. Unsupported modes also fail closed.

module isevision_fb_karate_compositor # (parameter DEFER_AMIGA_SELECTION = 0) (
    input wire clk, reset_n, clear,
    input wire palette_write, input wire [1: 0] palette_component,
    input wire [7: 0] palette_index, palette_data, input wire palette_8bit,
    input wire in_valid, display_enable, input wire [7: 0] copro, read_mask,
    input wire [23: 0] isevision_fb_rgb, amiga_rgb,
    input wire amiga_transparent, transparency_valid,
    output reg out_valid, output reg [23: 0] out_rgb, output reg selected_isevision_fb,
    output reg missing_transparency, unsupported_mode, requires_transparency
    );
    reg [7: 0] red [0: 255], green [0: 255], blue [0: 255];
    reg [255: 0] red_valid, green_valid, blue_valid;
    wire [7: 0] pal_value = palette_8bit ? palette_data: { palette_data [5: 0], 2'b0 };
    wire [7: 0] ri = isevision_fb_rgb [23: 16] & read_mask, gi = isevision_fb_rgb [15: 8] & read_mask, bi = isevision_fb_rgb [7: 0] & read_mask;
    reg [23: 0] mapped, raw, amiga;
    reg [7: 0] instruction;
    reg valid, enabled, transparent, metadata, initialized;
    wire mapped_mode = instruction [1: 0] == 0;
    wire known_mode = instruction [1: 0] <= 1;
    wire [23: 0] colour = mapped_mode ? mapped: raw;
    wire [3: 0] priority_mode = { instruction [4], instruction [5], instruction [6], colour [0] };
    reg select_colour, need_metadata;

    always @ * begin
        select_colour = 0;
        need_metadata = 0;
        case (priority_mode)
            0, 1, 2, 6: begin
                select_colour = transparent;
                need_metadata = 1;
            end
            4, 5, 3, 7: select_colour = (colour != 0);
            12, 13, 11, 15: select_colour = 1;
            default: select_colour = 0;
        endcase
    end

    always @ (posedge clk) begin
        if (palette_write && reset_n && ! clear) case (palette_component)
            0: red [palette_index] <= pal_value;
            1: green [palette_index] <= pal_value;
            2: blue [palette_index] <= pal_value;
        endcase
        mapped <= { red [ri], green [gi], blue [bi] };
    end

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            red_valid <= 0;
            green_valid <= 0;
            blue_valid <= 0;
            raw <= 0;
            amiga <= 0;
            instruction <= 0;
            valid <= 0;
            enabled <= 0;
            transparent <= 0;
            metadata <= 0;
            initialized <= 0;
            out_valid <= 0;
            out_rgb <= 0;
            selected_isevision_fb <= 0;
            missing_transparency <= 0;
            unsupported_mode <= 0;
            requires_transparency <= 0;
        end else if (clear) begin
            red_valid <= 0;
            green_valid <= 0;
            blue_valid <= 0;
            valid <= 0;
            out_valid <= 0;
            selected_isevision_fb <= 0;
            missing_transparency <= 0;
            unsupported_mode <= 0;
            requires_transparency <= 0;
        end else begin
            if (palette_write) case (palette_component)
                0: red_valid [palette_index] <= 1;
                1: green_valid [palette_index] <= 1;
                2: blue_valid [palette_index] <= 1;
            endcase
            raw <= isevision_fb_rgb;
            amiga <= amiga_rgb;
            instruction <= copro;
            valid <= in_valid;
            enabled <= display_enable;
            transparent <= amiga_transparent;
            metadata <= transparency_valid;
            initialized <= red_valid [ri] && green_valid [gi] && blue_valid [bi];
            out_valid <= valid;
            selected_isevision_fb <= valid && enabled && known_mode && (! mapped_mode || initialized) && (need_metadata && DEFER_AMIGA_SELECTION || select_colour && (! need_metadata || metadata));
            out_rgb <= enabled && known_mode && (! mapped_mode || initialized) && (need_metadata && DEFER_AMIGA_SELECTION || select_colour && (! need_metadata || metadata)) ? colour: amiga;
            // Defer only the Amiga-dependent decision; palette/stencil stays attached to this pixel.
            requires_transparency <= DEFER_AMIGA_SELECTION && valid && enabled && known_mode && (! mapped_mode || initialized) && need_metadata;
            missing_transparency <= valid && enabled && known_mode && need_metadata && ! metadata && ! DEFER_AMIGA_SELECTION;
            unsupported_mode <= valid && enabled && ! known_mode;
        end
    end
endmodule

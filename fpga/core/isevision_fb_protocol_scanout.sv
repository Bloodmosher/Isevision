// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Framebuffer pixel selection
//
// Use shared source coordinates to align framebuffer pixels with the Amiga layer. The display
// state decides whether a row is enabled and whether transparency is required. An inactive
// framebuffer must return the original Amiga image, including its border and background. Cached
// row data is qualified by the current generation before it can be displayed.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Runtime Isevision framebuffer overlay in native scaler coordinates. Geometry is supplied by
// the pipeline's frame-boundary snapshot. Nine-bit row tags cover all 290 CoPro
// lines; no application-specific tail blanking or synthetic padding is applied.

module isevision_fb_protocol_scanout # (parameter COMPOSE_PIPELINE = 0, PIXEL_BITS = 26) (
    input wire [8: 0] display_pairs, display_rows,
    input wire clk, reset_n, frame_start, raw_de, input wire [11: 0] x,
    input wire [10: 0] source_x, source_y, isevision_fb_origin_x, isevision_fb_origin_y,
    input wire source_visible, isevision_fb_geometry_valid, ecs_capture, hide_commands,
    input wire native_left_transparent, native_right_transparent,
    input wire [23: 0] native_left, native_right, input wire [7: 0] native_weight, input wire native_valid,
    output reg send, output reg [9: 0] request, input wire busy, completed, input wire [43: 0] reply,
    output wire [10: 0] buffer_address, other_address, input wire [PIXEL_BITS - 1: 0] buffer_data, other_data,
    output reg [23: 0] rgb, output reg mask, output reg [31: 0] underruns
    );
    reg epoch, generation_known, discard;
    reg [31: 0] frame_generation;
    reg [8: 0] next_row;
    reg [1: 0] available, bank_hires;
    reg [8: 0] tags [0: 1];
    reg completed_q, generation_match_q;
    reg [43: 0] reply_q;
    // The subpixel lookup arrives in the low two bits. Precompute both upper
    // differences so its borrow selects a result instead of rippling through it.
    wire [2: 0] dx_low = { 1'b0, source_x [1: 0] } - { 1'b0, isevision_fb_origin_x [1: 0] };
    (* keep *) wire [9: 0] dx_upper_clear;
    assign dx_upper_clear = { 1'b0, source_x [10: 2] } - { 1'b0, isevision_fb_origin_x [10: 2] };
    (* keep *) wire [9: 0] dx_upper_borrow;
    assign dx_upper_borrow = { 1'b0, source_x [10: 2] } + ~ { 1'b0, isevision_fb_origin_x [10: 2] };
    wire [11: 0] dx = { dx_low [2] ? dx_upper_borrow: dx_upper_clear, dx_low [1: 0] };
    wire [11: 0] dy = { 1'b0, source_y } - { 1'b0, isevision_fb_origin_y };
    // Stage 1 only forms coordinates. Window/bank comparisons use these
    // registered coordinates in stage 2 alongside the synchronous RAM read.
    reg [11: 0] dx1, dy1;
    reg row_bank1, high_resolution1, line_start1;
    wire in_y = ! dy1 [11] && dy1 < { 3'd0, display_rows };
    wire in_left = ! dx1 [11] && dx1 < { 1'b0, display_pairs, 2'b00 };
    wire in_right = (dx1 == 12'hfff) || (! dx1 [11] && dx1 < ({ 1'b0, display_pairs, 2'b00 } - 12'd1));
    wire [11: 0] dx_right1 = dx1 + 12'd1;
    wire [8: 0] row = dy1 [8: 0];
    wire line_ready = available [row [0]] && tags [row [0]] == row && ! discard;
    wire high_resolution = bank_hires [source_y [0] ^ isevision_fb_origin_y [0]];
    assign buffer_address = { row_bank1, dx1 [10: 2], high_resolution1 && dx1 [1] };
    assign other_address = { row_bank1, dx_right1 [10: 2], high_resolution1 && dx_right1 [1] };
    reg valid1, valid2, valid3, valid4, inside_left2, inside_right2;
    reg blank2, command1, command2;
    wire [PIXEL_BITS - 1: 0] left2 = buffer_data, right2 = other_data;
    reg [16: 0] product_a [0: 2], product_b [0: 2];
    // Keep the RAM/selection path separate from the DSP multiply pipeline.
    reg [23: 0] composed_left3, composed_right3;
    reg [7: 0] weight3;
    reg [8: 0] inverse_weight3;

    function automatic [23: 0] compose_key (input [23: 0] native_pixel, input [PIXEL_BITS - 1: 0] isevision_fb_pixel,
        input inside_pixel, input blank_pixel, input command_pixel, input key);
        reg take_isevision_fb, take_native;
        begin
            // Parallel, mutually exclusive selects preserve the original priority
            // without a priority-mux chain after the native color-key comparator.
            take_isevision_fb = ! blank_pixel && inside_pixel && isevision_fb_pixel [24] && (! isevision_fb_pixel [PIXEL_BITS - 1] || command_pixel || key);
            take_native = ! blank_pixel && ! command_pixel && (inside_pixel ? (! isevision_fb_pixel [24] || (isevision_fb_pixel [PIXEL_BITS - 1] && ! key)): ! key);
            compose_key = ({ 24 { take_isevision_fb } } & isevision_fb_pixel [23: 0]) | ({ 24 { take_native } } & native_pixel);
        end
    endfunction

    reg [23: 0] native_left3, native_right3;
    reg [PIXEL_BITS - 1: 0] isevision_fb_left3, isevision_fb_right3;
    reg key_left3, key_right3, left_inside3, right_inside3, blank3, command3, mix_valid3;
    reg [7: 0] weight_hold3;
    reg [8: 0] inverse_hold3;
    wire [23: 0] composed_left = compose_key (native_left, left2, inside_left2, blank2, command2, native_left_transparent);
    wire [23: 0] composed_right = compose_key (native_right, right2, inside_right2, blank2, command2,
    native_right_transparent);

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            epoch <= 0;
            generation_known <= 0;
            discard <= 0;
            frame_generation <= 0;
            next_row <= 0;
            available <= 0;
            bank_hires <= 0;
            tags [0] <= 0;
            tags [1] <= 0;
            completed_q <= 0;
            generation_match_q <= 0;
            reply_q <= 0;
            send <= 0;
            request <= 0;
            underruns <= 0;
            native_left3 <= 0;
            native_right3 <= 0;
            isevision_fb_left3 <= 0;
            isevision_fb_right3 <= 0;
            key_left3 <= 0;
            key_right3 <= 0;
            left_inside3 <= 0;
            right_inside3 <= 0;
            blank3 <= 0;
            command3 <= 0;
            mix_valid3 <= 0;
            weight_hold3 <= 0;
            inverse_hold3 <= 256;
            valid1 <= 0;
            valid2 <= 0;
            valid3 <= 0;
            valid4 <= 0;
            composed_left3 <= 0;
            composed_right3 <= 0;
            weight3 <= 0;
            inverse_weight3 <= 256;
            inside_left2 <= 0;
            inside_right2 <= 0;
            blank2 <= 0;
            command1 <= 0;
            command2 <= 0;
            dx1 <= 0;
            dy1 <= 0;
            line_start1 <= 0;
            row_bank1 <= 0;
            high_resolution1 <= 0;
            rgb <= 0;
            mask <= 0;
            for (integer c = 0; c < 3; c = c + 1) begin
                product_a [c] <= 0;
                product_b [c] <= 0;
            end
        end else begin
            completed_q <= completed;
            reply_q <= reply;
            generation_match_q <= reply [43: 12] == frame_generation;
            send <= 0;
            if (completed_q && reply_q [9] == epoch) begin
                if (! generation_known) begin
                    generation_known <= 1;
                    frame_generation <= reply_q [43: 12];
                end
                if (generation_known && ! generation_match_q) begin
                    discard <= 1;
                    available <= 0;
                end
                else if (! discard && reply_q [10]) begin
                    available [reply_q [0]] <= 1;
                    tags [reply_q [0]] <= reply_q [8: 0];
                    bank_hires [reply_q [0]] <= reply_q [11];
                end
            end
            if (! busy && ! send && ! completed && ! completed_q && ! discard && isevision_fb_geometry_valid && display_pairs > 0 && display_pairs <= 384 && display_rows > 0 && display_rows <= 290 && next_row < display_rows && ! available [next_row [0]] && ! frame_start) begin
                send <= 1;
                request <= { epoch, next_row [8: 0] };
                next_row <= next_row + 1'b1;
            end
            // Free each bank only after the native scaler has advanced beyond its row.
            // Both clients see the same row, including vertical repeats and cropping.
            if (line_start1 && in_y) begin
                for (integer b = 0; b < 2; b = b + 1) if (available [b] && tags [b] < row) available [b] <= 0;
                if (! line_ready && valid1) underruns <= underruns + 1'b1;
            end
            // Stage 1 registers coordinates; RAM addressing/adjacent increment
            // therefore cannot extend the native subpixel coordinate path.
            dx1 <= dx;
            dy1 <= dy;
            row_bank1 <= source_y [0] ^ isevision_fb_origin_y [0];
            high_resolution1 <= high_resolution;
            line_start1 <= x == 0 && raw_de;
            valid1 <= raw_de && source_visible && isevision_fb_geometry_valid && ! discard;
            // Control + three palette rows + shifted pan strip; presentation only.
            // Keep in sync with the native fallback mask in isevision_fb/video_scanout_filtered.sv.
            // Match the native fallback boundary: ECS has two captured lead-in rows.
            command1 <= hide_commands && source_y < ((ecs_capture === 1'b1) ? 7 : 5);
            // Stage 2 is the synchronous RAM read, aligned with native endpoints.
            // The composed endpoints are registered separately before multiplication.
            valid2 <= valid1 && ! discard && (! in_y || line_ready);
            inside_left2 <= in_y && in_left;
            inside_right2 <= in_y && in_right;
            blank2 <= 1'b0;
            command2 <= command1;
            // Stage 3 selects EACH endpoint before filtering, with a local register
            // so the line RAM does not feed through selection into a DSP multiplier.
            if (COMPOSE_PIPELINE) begin
                native_left3 <= native_left;
                native_right3 <= native_right;
                isevision_fb_left3 <= left2;
                isevision_fb_right3 <= right2;
                key_left3 <= native_left_transparent;
                key_right3 <= native_right_transparent;
                left_inside3 <= inside_left2;
                right_inside3 <= inside_right2;
                blank3 <= blank2;
                command3 <= command2;
                mix_valid3 <= valid2 && native_valid;
                weight_hold3 <= native_weight;
                inverse_hold3 <= 9'd256 - { 1'b0, native_weight };
                composed_left3 <= compose_key (native_left3, isevision_fb_left3, left_inside3, blank3, command3,
                key_left3);
                composed_right3 <= compose_key (native_right3, isevision_fb_right3, right_inside3, blank3, command3,
                key_right3);
                weight3 <= weight_hold3;
                inverse_weight3 <= inverse_hold3;
                valid3 <= mix_valid3;
            end else begin
                composed_left3 <= composed_left;
                composed_right3 <= composed_right;
                weight3 <= native_weight;
                inverse_weight3 <= 9'd256 - { 1'b0, native_weight };
                valid3 <= valid2 && native_valid;
            end
            // Stage 4 multiplies; stage 5 sums and rounds. The top-level compositor
            // delays native video, overlays and sync by one matching clock.
            for (integer c = 0; c < 3; c = c + 1) begin
                product_a [c] <= composed_left3 [c * 8 +: 8] * inverse_weight3;
                product_b [c] <= composed_right3 [c * 8 +: 8] * weight3;
                rgb [c * 8 +: 8] <= (product_a [c] + product_b [c] + 17'd128) >> 8;
            end
            valid4 <= valid3;
            mask <= valid4;
            if (frame_start) begin
                epoch <= ! epoch;
                next_row <= 0;
                available <= 0;
                generation_known <= 0;
                discard <= 0;
            end
        end
    end
endmodule

// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Shared scaler and transparency sampling
//
// The scaler maps HDMI positions into source coordinates and obtains adjacent pixels from line
// buffers. Horizontal linear interpolation combines color samples, while transparency and
// command visibility must remain aligned with those same samples. Integer mode uses the
// established fallback geometry. Register stages are intentional timing boundaries; moving a
// mask across a stage shifts composition relative to RGB.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Experimental Isevision framebuffer observer only; production RTL is unchanged.
// Full-width scanout with horizontal linear interpolation (8-bit phase).
// Vertical mapping and field scheduling match the preserved weave scanout.

module video_scanout_filtered # (
    parameter integer ISEVISION_FB_WIDTH = 1472, ISEVISION_FB_HEIGHT = 236, NATIVE_BLOOM_TEST = 0, BLOOM_LIGHT = 0,
    BLOOM = 0, SELECTABLE = 0, MULTI_OUTPUT = 0, ROW_BITS = 10, H_ACTIVE = 1920, V_ACTIVE = 1080, V_TOTAL = 1125
    ) (
    output wire bloom_pixel_used,
    input wire bloom_native_reply, bloom_reply, bloom_inhibit, input wire [95: 0] bloom_current, bloom_next,
    output wire [10: 0] source_x, source_y,
    output reg [10: 0] isevision_fb_origin_x, isevision_fb_origin_y, output reg isevision_fb_geometry_valid,
    output wire native_left_transparent, native_right_transparent,
    output wire source_visible, output wire [23: 0] native_left, native_right,
    output wire [7: 0] native_weight, output wire native_valid,
    input wire ecs_capture, hide_commands, input wire output_720, output wire integer_fallback,
    input wire integer_mode, input wire [1: 0] pixel_width,
    input wire clk, reset_n, enable, input wire [2: 0] mode_flags,
    input wire [11: 0] x, y, input wire raw_de, raw_hs, raw_vs,
    output reg send, output reg [ROW_BITS + 1: 0] request, input wire busy, completed,
    input wire [27: 0] reply,
    output wire [9: 0] buffer_address, input wire [127: 0] buffer_data, buffer_next_data,
    output wire command_pixels, output reg [23: 0] rgb, output reg de, hs, vs,
    output reg [31: 0] underruns
    );
    wire [11: 0] h_active = (MULTI_OUTPUT && output_720) ? 12'd1280: H_ACTIVE;
    wire [11: 0] v_active = (MULTI_OUTPUT && output_720) ? 12'd720: V_ACTIVE;
    wire [11: 0] v_total = (MULTI_OUTPUT && output_720) ? 12'd750: V_TOTAL;
    assign integer_fallback = SELECTABLE && requested_integer && ! use_integer;
    wire geometry_start = SELECTABLE && completed && pending_frame;
    wire [1: 0] geo_shift;
    wire [3: 0] geo_xscale, geo_yscale;
    wire [11: 0] geo_left, geo_right, geo_top, geo_bottom;
    wire geo_ready;
    video_integer_geometry # (.H_ACTIVE (H_ACTIVE),.V_ACTIVE (V_ACTIVE),.MULTI_OUTPUT (MULTI_OUTPUT)) geometry (
    .output_720,
    .clk,.reset_n,.start (geometry_start),.width (reply [25: 14]),.height (reply [13: 3]),.pixel_width,
    .shift (geo_shift),.xscale (geo_xscale),.yscale (geo_yscale),
    .left (geo_left),.right (geo_right),.top (geo_top),.bottom (geo_bottom),.ready (geo_ready));
    // Presentation-only command area. AGA uses rows 0..4; ECS capture
    // begins at raster 16 and the observed control is at raster 18, so its
    // control/palette/pan area occupies captured rows 2..6. Include the lead-in.
    // Includes the pan strip shifted down by a three-row palette upload (Karate v5).
    // Keep this boundary in sync with isevision_fb_game_shared_scanout.
    // Preserve all input samples, DDR contents, requests, and sync signals.
    localparam EXTRA_DISPLAY_STAGE = BLOOM && BLOOM_LIGHT;
    reg [4: 0] command_row_pipe;
    assign command_pixels = (hide_commands === 1'b1) && command_row_pipe [EXTRA_DISPLAY_STAGE ? 4: 3];
    reg [1: 0] command_banks;
    reg pending_command_row;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            command_row_pipe <= 0;
            command_banks <= 0;
            pending_command_row <= 0;
        end
        else begin
            // Tag the fetched bank, not the vertical accumulator (which runs one line ahead).
            if (enable && x == 0 && ! busy && ! send && request_allowed && ! request_descriptor)
            pending_command_row <= ! request_row || requested_row < ((ecs_capture === 1'b1) ? 7 : 5);
            if (completed && ! pending_frame) command_banks [pending_bank] <= pending_command_row;
            command_row_pipe <= { command_row_pipe [3: 0], raw_de && command_banks [y [0]] };
        end
    end
    // Export the SAME captured row and horizontal transform used by native RGB.
    // Retain sub-lores position for the higher-resolution Isevision framebuffer background even
    // when native integer mode repeats a selected Amiga sample.
    // Descriptor-time lookup; no divider or variable shift in the pixel path.

    function automatic [15: 0] subpixel_table (input [1: 0] shift, input [3: 0] scale);
        case ({ shift, scale })
            6'h01: subpixel_table = 16'h0000;
            6'h02: subpixel_table = 16'hfa50;
            6'h03: subpixel_table = 16'ha540;
            6'h04: subpixel_table = 16'h5500;
            6'h05: subpixel_table = 16'h5400;
            6'h06: subpixel_table = 16'h5000;
            6'h07: subpixel_table = 16'h4000;
            6'h08: subpixel_table = 16'h0000;
            6'h11: subpixel_table = 16'h0000;
            6'h12: subpixel_table = 16'he4e4;
            6'h13: subpixel_table = 16'h0e90;
            6'h14: subpixel_table = 16'hfa50;
            6'h15: subpixel_table = 16'ha940;
            6'h16: subpixel_table = 16'ha540;
            6'h17: subpixel_table = 16'h9500;
            6'h18: subpixel_table = 16'h5500;
            6'h21: subpixel_table = 16'h0000;
            6'h22: subpixel_table = 16'h8888;
            6'h23: subpixel_table = 16'h4924;
            6'h24: subpixel_table = 16'he4e4;
            6'h25: subpixel_table = 16'h4390;
            6'h26: subpixel_table = 16'h0e90;
            6'h27: subpixel_table = 16'h3a50;
            6'h28: subpixel_table = 16'hfa50;
            6'h31: subpixel_table = 16'h0000;
            6'h32: subpixel_table = 16'h0000;
            6'h33: subpixel_table = 16'h8618;
            6'h34: subpixel_table = 16'h8888;
            6'h35: subpixel_table = 16'hd234;
            6'h36: subpixel_table = 16'h4924;
            6'h37: subpixel_table = 16'h24e4;
            6'h38: subpixel_table = 16'he4e4;
            default: subpixel_table = 0;
        endcase
    endfunction
    reg [15: 0] subpixel_offsets;
    reg [10: 0] source_banks [0: 1], pending_source_row;
    // Integer sx advances in whole sample groups, leaving the low shift bits
    // zero. The subpixel offset fits those bits, so OR is exact and avoids a
    // carry-propagating addition before the shared scaler's origin subtraction.
    assign source_x = sx | { 9'd0, (use_integer ? subpixel_offsets [{ xrepeat [2: 0], 1'b0 } +: 2]: 2'd0) };
    assign source_y = source_banks [y [0]];
    assign source_visible = raw_de && (! use_integer || integer_inside);
    assign native_left_transparent = left_key_p2;
    assign native_right_transparent = right_key_p2;
    assign native_left = left_p2;
    assign native_right = right_p2;
    assign native_weight = weight_p2;
    assign native_valid = valid_p2;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            source_banks [0] <= 0;
            source_banks [1] <= 0;
            pending_source_row <= 0;
            isevision_fb_origin_x <= 0;
            isevision_fb_origin_y <= 0;
            isevision_fb_geometry_valid <= 0;
        end
        else begin
            if (enable && x == 0 && ! busy && ! send && request_allowed && ! request_descriptor)
            pending_source_row <= request_row ? requested_row: 0;
            if (completed && ! pending_frame) source_banks [pending_bank] <= pending_source_row;
            if (completed && pending_frame) begin
                isevision_fb_geometry_valid <= reply [27] && reply [25: 14] >= ISEVISION_FB_WIDTH && reply [13: 3] >= ISEVISION_FB_HEIGHT;
                isevision_fb_origin_x <= (reply [25: 14] - ISEVISION_FB_WIDTH) >> 1;
                isevision_fb_origin_y <= (reply [13: 3] - ISEVISION_FB_HEIGHT) >> 1;
            end
        end
    end
    reg use_integer, requested_integer;
    reg [1: 0] sample_shift;
    reg [3: 0] repeat_x, repeat_y, xrepeat, yrepeat, xlast, ylast;
    reg [3: 0] yrepeat_prepared;
    reg [11: 0] window_last, following_y;
    reg integer_advance;
    reg [ROW_BITS - 1: 0] integer_next;
    reg [11: 0] window_left, window_right, window_top, window_bottom;
    reg [ROW_BITS - 1: 0] integer_row;
    reg inside_p1;
    reg [11: 0] window_left_prev, window_right_prev;
    reg integer_horizontal;
    // Prepare the next pixel's horizontal membership one clock early. The x==0
    // case handles line wrap without assuming a fixed total line length.
    wire horizontal_inside = x == 0 ? (window_left == 0): integer_horizontal;
    wire integer_inside = horizontal_inside && y >= window_top && y < window_bottom;

    reg underrun_event;
    reg descriptor_valid;
    reg [11: 0] width;
    reg [10: 0] height;
    reg [2: 0] flags;
    reg [1: 0] bank_ready;
    reg pending_frame, pending_bank, line_good, frame_bad;
    reg [10: 0] sx;
    reg [ROW_BITS - 1: 0] sy;
    reg [12: 0] xphase, yphase;
    reg [1: 0] lane;
    // Diagnostic selection travels with each completed line, never directly across clocks.
    // NATIVE_BLOOM_TEST: 1 uses native RAM through bloom lanes; 2 forces native lanes.
    reg [1: 0] native_bloom_banks;
    reg native_bloom_p1, native_bloom_p2;
    reg [1: 0] bloom_banks;
    reg bloom_p1, bloom_p2, bloom_p3, bloom_p4, bloom_p5;
    assign bloom_pixel_used = BLOOM && (EXTRA_DISPLAY_STAGE ? bloom_p5: bloom_p4);
    reg [23: 0] display_left_p2, display_right_p2;
    reg [23: 0] display_left_p3, display_right_p3;
    reg [3: 0] display_left_select_p1;
    // Keep background work and its bank-valid activity unchanged; isolate only
    // the lane branch selected for display, using the same per-bank reply flag.
    wire select_bloom_lanes = bloom_p1 && ! (NATIVE_BLOOM_TEST == 2 && native_bloom_p1);
    reg [7: 0] display_left_select_p2;
    reg [9: 0] display_right_select_p2;
    // Stage 2 registers complete RAM words, allowing RAM output-register packing.
    // Lane/bloom selection follows in stage 3, before the registered DSP multiply.
    reg [127: 0] native_word_p2;
    reg [95: 0] bloom_word_p2;
    reg [23: 0] native_next_p2, bloom_next_p2;
    // Preserve the RAM-facing registers; switch sources at the existing lane selector.
    wire [95: 0] selected_bloom_word = (NATIVE_BLOOM_TEST == 1 && native_bloom_p2) ?
    { native_word_p2 [119: 96], native_word_p2 [87: 64], native_word_p2 [55: 32], native_word_p2 [23: 0] }: bloom_word_p2;
    wire [23: 0] selected_bloom_next = (NATIVE_BLOOM_TEST == 1 && native_bloom_p2) ? native_next_p2: bloom_next_p2;
    reg [7: 0] display_weight_p3;
    reg [8: 0] display_inverse_weight_p3;

    always @ (posedge clk) if (EXTRA_DISPLAY_STAGE) begin
        native_word_p2 <= buffer_data;
        bloom_word_p2 <= bloom_current;
        native_next_p2 <= buffer_next_data [23: 0];
        bloom_next_p2 <= bloom_next [23: 0];
    end
    wire [23: 0] original_right = ({ 24 { right_select_p1 [0] } } & buffer_data [23: 0]) |
    ({ 24 { right_select_p1 [1] } } & buffer_data [55: 32]) |
    ({ 24 { right_select_p1 [2] } } & buffer_data [87: 64]) |
    ({ 24 { right_select_p1 [3] } } & buffer_data [119: 96]) |
    ({ 24 { right_select_p1 [4] } } & buffer_next_data [23: 0]);

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            native_bloom_banks <= 0;
            native_bloom_p1 <= 0;
            native_bloom_p2 <= 0;
            bloom_banks <= 0;
            bloom_p1 <= 0;
            bloom_p2 <= 0;
            bloom_p3 <= 0;
            bloom_p4 <= 0;
            bloom_p5 <= 0;
            display_left_p2 <= 0;
            display_right_p2 <= 0;
            display_left_p3 <= 0;
            display_right_p3 <= 0;
            display_left_select_p1 <= 1;
            display_left_select_p2 <= 1;
            display_right_select_p2 <= 0;
            display_weight_p3 <= 0;
            display_inverse_weight_p3 <= 256;
        end else begin
            if (completed && ! pending_frame) begin
                bloom_banks [pending_bank] <= bloom_reply;
                native_bloom_banks [pending_bank] <= NATIVE_BLOOM_TEST && bloom_native_reply;
            end
            if (completed && pending_frame) native_bloom_banks <= 0;
            native_bloom_p1 <= NATIVE_BLOOM_TEST && native_bloom_banks [y [0]];
            native_bloom_p2 <= native_bloom_p1;
            if (completed && pending_frame) bloom_banks <= 0;
            bloom_p1 <= BLOOM && bloom_banks [y [0]] && ! bloom_inhibit;
            bloom_p2 <= bloom_p1;
            bloom_p3 <= bloom_p2;
            bloom_p4 <= bloom_p3 && (EXTRA_DISPLAY_STAGE || valid_p3);
            bloom_p5 <= bloom_p4 && valid_p4;
            display_left_select_p1 <= 4'b1 << sx [1: 0];
            display_left_select_p2 <= select_bloom_lanes ? { display_left_select_p1, 4'd0 }: { 4'd0, display_left_select_p1 };
            display_right_select_p2 <= select_bloom_lanes ? { right_select_p1, 5'd0 }: { 5'd0, right_select_p1 };
            display_weight_p3 <= weight_p2;
            display_inverse_weight_p3 <= inverse_weight_p2;
            if (EXTRA_DISPLAY_STAGE) begin
                display_left_p3 <= ({ 24 { display_left_select_p2 [0] } } & native_word_p2 [0 +: 24]) |
                ({ 24 { display_left_select_p2 [1] } } & native_word_p2 [32 +: 24]) |
                ({ 24 { display_left_select_p2 [2] } } & native_word_p2 [64 +: 24]) |
                ({ 24 { display_left_select_p2 [3] } } & native_word_p2 [96 +: 24]) |
                ({ 24 { display_left_select_p2 [4] } } & selected_bloom_word [0 +: 24]) |
                ({ 24 { display_left_select_p2 [5] } } & selected_bloom_word [24 +: 24]) |
                ({ 24 { display_left_select_p2 [6] } } & selected_bloom_word [48 +: 24]) |
                ({ 24 { display_left_select_p2 [7] } } & selected_bloom_word [72 +: 24]);
                display_right_p3 <= ({ 24 { display_right_select_p2 [0] } } & native_word_p2 [0 +: 24]) |
                ({ 24 { display_right_select_p2 [1] } } & native_word_p2 [32 +: 24]) |
                ({ 24 { display_right_select_p2 [2] } } & native_word_p2 [64 +: 24]) |
                ({ 24 { display_right_select_p2 [3] } } & native_word_p2 [96 +: 24]) |
                ({ 24 { display_right_select_p2 [4] } } & native_next_p2) |
                ({ 24 { display_right_select_p2 [5] } } & selected_bloom_word [0 +: 24]) |
                ({ 24 { display_right_select_p2 [6] } } & selected_bloom_word [24 +: 24]) |
                ({ 24 { display_right_select_p2 [7] } } & selected_bloom_word [48 +: 24]) |
                ({ 24 { display_right_select_p2 [8] } } & selected_bloom_word [72 +: 24]) |
                ({ 24 { display_right_select_p2 [9] } } & selected_bloom_next);
            end else begin
                display_left_p2 <= bloom_p1 ? bloom_current [23: 0]: buffer_data [lane * 32 +: 24];
                display_right_p2 <= bloom_p1 ? (right_select_p1 [4] ? bloom_next [23: 0]: bloom_current [23: 0]): original_right;
            end
        end
    end
    reg de_pipe, hs_pipe, vs_pipe;
    localparam PHASE_BITS = $clog2 (H_ACTIVE);
    (* ramstyle = "M10K" *) reg [7: 0] weights [0: (1 << PHASE_BITS) - 1];
    integer wi;
    initial for (wi = 0; wi < (1 << PHASE_BITS); wi = wi + 1)
    weights [wi] = wi < H_ACTIVE ? (wi * 256) / H_ACTIVE: 255;
    (* ramstyle = "M10K" *) reg [7: 0] weights720 [0: 2047];
    initial for (integer j = 0; j < 2048; j = j + 1) weights720 [j] = j < 1280 ? (j * 256) / 1280: 255;
    // Unreset synchronous ROM reads infer M10K blocks. Register selectors
    // alongside both ROM outputs to preserve stage-1 behavior and latency.
    reg [7: 0] weight_full_q, weight_720_q, weight_p2;
    reg weight_integer_p1, weight_small_p1;
    wire [7: 0] weight_p1 = weight_integer_p1 ? 8'd0: weight_small_p1 ? weight_720_q: weight_full_q;

    always @ (posedge clk) begin
        weight_full_q <= weights [xphase [PHASE_BITS - 1: 0]];
        weight_720_q <= weights720 [xphase [10: 0]];
    end
    reg [8: 0] inverse_weight_p2;
    reg last_p1;
    reg [4: 0] right_select_p1;
    // Keep sample-selection registers in fabric near the line RAM. Packing
    // these into distant DSP input banks made the RAM-to-mux route critical.
    // Native endpoint timing stays at stage 2 for the shared Isevision framebuffer scaler.
    // In the five-stage light build these endpoints feed Isevision framebuffer composition,
    // not DSP inputs. Allow the lane-select LUT and register to pack together.
    // Keep the older four-stage builds' DSP-packing restriction.
    `ifndef BLOOM_LIGHT_NATIVE_PACKING
    (* altera_attribute = "-name AUTO_PACKED_REGISTERS_STRATIXII OFF" *)
    `endif
    reg [23: 0] left_p2, right_p2;
    reg left_key_p2, right_key_p2;
    reg valid_p2, valid_p3, valid_p4, de_p2, de_p3, de_p4, hs_p2, hs_p3, hs_p4, vs_p2, vs_p3, vs_p4;
    reg [16: 0] product_a [0: 2], product_b [0: 2];

    wire [1: 0] right_lane = lane + 2'd1;
    integer ch;
    // Descriptor-time offsets let each pixel calculate remainder and wrap
    // together in one adder, instead of add -> compare -> subtract. Both output
    // widths are cached so even an output-mode change has identical timing.
    reg [14: 0] xoffset_full1, xoffset_full2, xoffset_7201, xoffset_7202;
    wire [14: 0] xoffset1 = (MULTI_OUTPUT && output_720) ? xoffset_7201: xoffset_full1;
    wire [14: 0] xoffset2 = (MULTI_OUTPUT && output_720) ? xoffset_7202: xoffset_full2;
    wire [14: 0] xremainder1 = { 2'b0, xphase } + xoffset1;
    wire [14: 0] xremainder2 = { 2'b0, xphase } + xoffset2;
    wire [13: 0] xsum = xphase + width, ysum = yphase + height;
    // Precompute the next source row during the line, before the x==0 request.
    reg [ROW_BITS - 1: 0] next_y;
    reg [1: 0] y_advance;
    reg [13: 0] ysum_prepared;
    reg [12: 0] yphase_prepared;
    reg following_visible, following_last;
    // Mutually exclusive request classes: avoid a priority mux through the
    // entire raster/descriptor decision tree into each request bit.
    // Select between constant comparisons, not between limits ahead of a
    // subtract/compare chain. Cycle-identical, including output-mode changes.
    wire visible_line = (MULTI_OUTPUT && output_720) ? y < 12'd720: y < V_ACTIVE;
    wire last_line = (MULTI_OUTPUT && output_720) ? y == 12'd749: y == V_TOTAL - 1;
    wire geometry_line = (MULTI_OUTPUT && output_720) ? y == 12'd748: y == V_TOTAL - 2;
    wire request_row = (MULTI_OUTPUT && output_720) ? y < 12'd719: y < V_ACTIVE - 1;
    wire request_descriptor = (MULTI_OUTPUT && output_720) ? y == 12'd720: y == V_ACTIVE;
    wire request_first = last_line;
    wire request_allowed = request_descriptor || (matching && (request_row || request_first));
    wire [ROW_BITS - 1: 0] requested_row = use_integer ? integer_next: next_y;
    wire matching = descriptor_valid && flags == mode_flags && enable;
    wire good = matching && ! frame_bad && (x == 0 ? bank_ready [y [0]]: line_good);
    assign buffer_address = { y [0], sx [10: 2] };

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            following_visible <= 1;
            following_last <= 0;
            window_left_prev <= 0;
            window_right_prev <= 0;
            integer_horizontal <= 0;
            yrepeat_prepared <= 0;
            window_last <= 0;
            following_y <= 0;
            integer_advance <= 0;
            integer_next <= 0;
            xlast <= 0;
            ylast <= 0;
            subpixel_offsets <= 0;
            requested_integer <= 0;
            use_integer <= 0;
            sample_shift <= 0;
            repeat_x <= 1;
            repeat_y <= 1;
            xrepeat <= 0;
            yrepeat <= 0;
            window_left <= 0;
            window_right <= 0;
            window_top <= 0;
            window_bottom <= 0;
            integer_row <= 0;
            inside_p1 <= 0;
            underrun_event <= 0;
            send <= 0;
            request <= 0;
            descriptor_valid <= 0;
            width <= 0;
            height <= 0;
            flags <= 0;
            bank_ready <= 0;
            pending_frame <= 0;
            pending_bank <= 0;
            line_good <= 0;
            frame_bad <= 1;
            xoffset_full1 <= - H_ACTIVE;
            xoffset_full2 <= - 2 * H_ACTIVE;
            xoffset_7201 <= - 15'd1280;
            xoffset_7202 <= - 15'd2560;
            sx <= 0;
            sy <= 0;
            xphase <= 0;
            yphase <= 0;
            lane <= 0;
            next_y <= 0;
            y_advance <= 0;
            ysum_prepared <= 0;
            yphase_prepared <= 0;
            weight_integer_p1 <= 1;
            weight_small_p1 <= 0;
            weight_p2 <= 0;
            inverse_weight_p2 <= 256;
            last_p1 <= 0;
            right_select_p1 <= 0;
            left_p2 <= 0;
            right_p2 <= 0;
            left_key_p2 <= 0;
            right_key_p2 <= 0;
            valid_p4 <= 0;
            de_p4 <= 0;
            hs_p4 <= 0;
            vs_p4 <= 0;
            valid_p2 <= 0;
            valid_p3 <= 0;
            de_p2 <= 0;
            de_p3 <= 0;
            hs_p2 <= 0;
            hs_p3 <= 0;
            vs_p2 <= 0;
            vs_p3 <= 0;
            for (ch = 0; ch < 3; ch = ch + 1) begin
                product_a [ch] <= 0;
                product_b [ch] <= 0;
            end
            rgb <= 0;
            de <= 0;
            hs <= 0;
            vs <= 0;
            de_pipe <= 0;
            hs_pipe <= 0;
            vs_pipe <= 0;
            underruns <= 0;
        end else begin
            send <= 0;
            if (enable && x == 0 && ! busy && ! send && request_allowed) begin
                request <= { request_descriptor, request_row && ~ y [0],
                requested_row & { ROW_BITS { request_row } } };
                send <= 1;
                pending_frame <= request_descriptor;
                if (! request_descriptor) pending_bank <= request_row && ~ y [0];
            end
            underrun_event <= 0;
            // Count the registered event, keeping raster/decode logic out of the
            // 32-bit diagnostic increment path. Pixel and sync timing are unchanged.
            if (underrun_event) underruns <= underruns + 1'b1;
            integer_horizontal <= (window_left == 0 || x >= window_left_prev) && x < window_right_prev;
            // Both stages settle during the preceding line, before x==0 uses next_y.
            // The sum and remainder settle between line boundaries. Separating
            // them removes an add/compare/subtract chain from the pixel clock path.
            ysum_prepared <= ysum;
            yphase_prepared <= ysum_prepared >= 2 * v_active ? ysum_prepared - 2 * v_active:
            ysum_prepared >= v_active ? ysum_prepared - v_active: ysum_prepared;
            y_advance <= ysum_prepared >= 2 * v_active ? 2: ysum_prepared >= v_active ? 1: 0;
            next_y <= sy + y_advance;
            // Calculate the request for the following output line ahead of x==0.
            // Each stage settles during the preceding line, including vertical blank.
            // The repeat counter and geometry are stable between line boundaries.
            // Prepare wrap/increment here so raster qualification does not share its
            // update path with a counter carry and wrap mux. No output stage is added.
            yrepeat_prepared <= yrepeat == ylast ? 4'd0: yrepeat + 4'd1;
            following_y <= last_line ? 12'd0: y + 12'd1;
            // At x==0 these describe the newly entered line. They settle throughout
            // the preceding line, removing raster comparisons from the row-state mux.
            following_visible <= (MULTI_OUTPUT && output_720) ? following_y < 12'd720: following_y < V_ACTIVE;
            following_last <= (MULTI_OUTPUT && output_720) ? following_y == 12'd749: following_y == V_TOTAL - 1;
            integer_advance <= following_y >= window_top && following_y < window_last && yrepeat == ylast;
            integer_next <= integer_row + integer_advance;
            lane <= sx [1: 0];
            inside_p1 <= ! use_integer || integer_inside;
            if (geometry_start) requested_integer <= integer_mode;
            // Commit geometry well inside vertical blank, before the first-row prefetch.
            if (x == 0 && geometry_line) begin
                use_integer <= SELECTABLE && requested_integer && geo_ready;
                subpixel_offsets <= subpixel_table (geo_shift, geo_xscale);
                sample_shift <= geo_shift;
                repeat_x <= geo_xscale;
                repeat_y <= geo_yscale;
                xlast <= geo_xscale - 4'd1;
                ylast <= geo_yscale - 4'd1;
                window_last <= geo_bottom - 12'd1;
                window_left_prev <= geo_left - 12'd1;
                window_right_prev <= geo_right - 12'd1;
                window_left <= geo_left;
                window_right <= geo_right;
                window_top <= geo_top;
                window_bottom <= geo_bottom;
            end
            // Stage 1: RAM words, lane, edge clamp and interpolation weight.
            weight_integer_p1 <= use_integer;
            weight_small_p1 <= MULTI_OUTPUT && output_720;
            last_p1 <= ({ 1'b0, sx } + 12'd1) >= width;
            // Decode the clamped adjacent lane before RAM data arrives.
            right_select_p1 <= (({ 1'b0, sx } + 12'd1) >= width ? 5'b00001: 5'b00010) << sx [1: 0];
            de_pipe <= raw_de && enable;
            hs_pipe <= raw_hs;
            vs_pipe <= raw_vs;
            // Stage 2: choose adjacent samples, including a 128-bit word boundary.
            left_key_p2 <= buffer_data [lane * 32 + 24];
            right_key_p2 <= (right_select_p1 [0] & buffer_data [24]) |
            (right_select_p1 [1] & buffer_data [56]) |
            (right_select_p1 [2] & buffer_data [88]) |
            (right_select_p1 [3] & buffer_data [120]) |
            (right_select_p1 [4] & buffer_next_data [24]);
            left_p2 <= buffer_data [lane * 32 +: 24];
            right_p2 <= ({ 24 { right_select_p1 [0] } } & buffer_data [23: 0]) |
            ({ 24 { right_select_p1 [1] } } & buffer_data [55: 32]) |
            ({ 24 { right_select_p1 [2] } } & buffer_data [87: 64]) |
            ({ 24 { right_select_p1 [3] } } & buffer_data [119: 96]) |
            ({ 24 { right_select_p1 [4] } } & buffer_next_data [23: 0]);
            weight_p2 <= weight_p1;
            // Register the complement before the DSP input, preserving stage latency.
            inverse_weight_p2 <= 9'd256 - { 1'b0, weight_p1 };
            valid_p2 <= de_pipe && line_good && ! frame_bad && matching && inside_p1;
            de_p2 <= de_pipe;
            hs_p2 <= hs_pipe;
            vs_p2 <= vs_pipe;
            // Light-only display uses stages 3/4/5 for selection/multiply/sum.
            // Native endpoints exported to Isevision framebuffer remain at their original stage 2.
            for (ch = 0; ch < 3; ch = ch + 1) begin
                product_a [ch] <= (EXTRA_DISPLAY_STAGE ? display_left_p3 [ch * 8 +: 8]: (BLOOM ? display_left_p2 [ch * 8 +: 8]: left_p2 [ch * 8 +: 8])) * (EXTRA_DISPLAY_STAGE ? display_inverse_weight_p3: inverse_weight_p2);
                product_b [ch] <= (EXTRA_DISPLAY_STAGE ? display_right_p3 [ch * 8 +: 8]: (BLOOM ? display_right_p2 [ch * 8 +: 8]: right_p2 [ch * 8 +: 8])) * (EXTRA_DISPLAY_STAGE ? display_weight_p3: weight_p2);
            end
            valid_p3 <= valid_p2;
            de_p3 <= de_p2;
            hs_p3 <= hs_p2;
            vs_p3 <= vs_p2;
            valid_p4 <= valid_p3;
            de_p4 <= de_p3;
            hs_p4 <= hs_p3;
            vs_p4 <= vs_p3;
            for (ch = 0; ch < 3; ch = ch + 1)
            rgb [ch * 8 +: 8] <= (EXTRA_DISPLAY_STAGE ? valid_p4: valid_p3) ? ((product_a [ch] + product_b [ch] + 17'd128) >> 8): 8'd0;
            de <= EXTRA_DISPLAY_STAGE ? de_p4: de_p3;
            hs <= EXTRA_DISPLAY_STAGE ? hs_p4: hs_p3;
            vs <= EXTRA_DISPLAY_STAGE ? vs_p4: vs_p3;
            if (completed) begin
                if (pending_frame) begin
                    xoffset_full1 <= { 3'b0, reply [25: 14] } - H_ACTIVE;
                    xoffset_full2 <= { 3'b0, reply [25: 14] } - 2 * H_ACTIVE;
                    xoffset_7201 <= { 3'b0, reply [25: 14] } - 15'd1280;
                    xoffset_7202 <= { 3'b0, reply [25: 14] } - 15'd2560;
                    descriptor_valid <= reply [27];
                    width <= reply [25: 14];
                    height <= reply [13: 3];
                    flags <= reply [2: 0];
                end else bank_ready [pending_bank] <= reply [26];
            end
            // Independent sticky fault update avoids the geometry/descriptor priority
            // mux. Last line is outside the active region in both output profiles.
            if (! enable) frame_bad <= 1;
            else if (x == 0 && last_line) frame_bad <= ! matching;
            else if (x == 0 && visible_line && (! matching || ! bank_ready [y [0]])) frame_bad <= 1;
            if (! enable) begin
                line_good <= 0;
                sx <= 0;
                sy <= 0;
                xphase <= 0;
                yphase <= 0;
                bank_ready <= 0;
            end
            else begin
                if (x == 0) begin
                    if (following_visible) begin
                        sy <= next_y;
                        yphase <= yphase_prepared;
                    end
                    else if (following_last) begin
                        sy <= 0;
                        yphase <= 0;
                    end
                end
                if (use_integer) begin
                    xphase <= 0;
                    if (! horizontal_inside) begin
                        sx <= 0;
                        xrepeat <= 0;
                    end
                    else if (xrepeat == xlast) begin
                        sx <= sx + (11'd1 << sample_shift);
                        xrepeat <= 0;
                    end
                    else xrepeat <= xrepeat + 1'b1;
                end else if (x >= h_active) begin
                    sx <= 0;
                    xphase <= 0;
                end
                else begin
                    if (! xremainder2 [14]) begin
                        sx <= sx + 2'd2;
                        xphase <= xremainder2 [12: 0];
                    end
                    else if (! xremainder1 [14]) begin
                        sx <= sx + 1'b1;
                        xphase <= xremainder1 [12: 0];
                    end
                    else xphase <= xsum;
                end
                if (x == 0) begin
                    if (visible_line) begin
                        line_good <= good;
                        bank_ready [y [0]] <= 0;
                        if (! good) begin
                            if (! frame_bad && matching) underrun_event <= 1;
                        end

                        if (use_integer) begin
                            integer_row <= integer_next;
                            if (y >= window_top && y < window_bottom) yrepeat <= yrepeat_prepared;
                            else yrepeat <= 0;
                        end
                    end else if (request_descriptor) begin
                        line_good <= 0;
                        bank_ready <= 0;
                    end else if (last_line) begin
                        integer_row <= 0;
                        yrepeat <= 0;
                        xrepeat <= 0;
                        bank_ready <= 0;
                        line_good <= 0;
                    end
                end
            end
        end
    end
endmodule

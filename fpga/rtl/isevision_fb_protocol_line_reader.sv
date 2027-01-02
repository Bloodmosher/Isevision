// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Framebuffer row fetch
//
// Issue DDR reads for the selected native row and convert returning beats into line-buffer
// pixels. Byte/bank ordering follows the legacy protocol layout. Completion identifies a fully
// populated line; it must not race ahead of the final write into the line buffer.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Runtime raster reader with an optional established panorama display policy.
// Executes hidden CoPro lines as well as visible lines; first-line Add_Load is
// never rewritten. Unknown counter state may run hidden lines until a reload.
// FIELD wrap follows isevision_fb_karate_raster's pinned reference model and still needs
// hardware qualification beyond the captured game profile.

module isevision_fb_protocol_line_reader # (parameter SUPPORT_PANORAMA = 0) (
    input wire panorama_compatibility,
    input wire [8: 0] pairs, input wire [8: 0] left_pairs, input wire hidden_line,
    input wire clk, reset_n, enable, request_valid, input wire [9: 0] request,
    output wire request_ready, output reg request_done, output reg [10: 0] reply,
    input wire [7: 0] copro, input wire [16: 0] address_load, input wire loaded_field,
    output wire cmd_valid, cmd_write, output wire [31: 0] cmd_address, output wire [8: 0] cmd_beats,
    input wire cmd_ready, done, error, input wire [127: 0] read_data, input wire read_valid, output wire read_ready,
    output wire line_write, output wire [10: 0] line_address, output wire [23: 0] line_data,
    output reg [31: 0] completed_lines, failed_lines
    );
    localparam IDLE = 0, RESET_RASTER = 1, START_LINE = 2, ADDRESSES = 3, LOOK = 4, COMMAND = 5, DATA = 6, WAIT_DONE = 7, COMPOSE = 8, ADVANCE = 9, END_LINE = 10, FINISH = 11, CONSUME = 12, SKIP_PAIR = 13, HIDDEN_PAIR = 14;
    reg [3: 0] state;
    reg [9: 0] held;
    reg [8: 0] next_row;
    reg [8: 0] held_pairs, held_left;
    reg held_hidden, address_known, held_panorama;
    reg [8: 0] pair_index;
    reg [1: 0] component;
    reg bank_sample;
    reg [23: 0] colour;
    localparam CACHE_WORDS = SUPPORT_PANORAMA ? 128: 64, CACHE_SLOTS = SUPPORT_PANORAMA ? 12: 6;
    reg [20: 0] addresses [0: 5];
    (* ramstyle = "M10K" *) reg [127: 0] cache_r [0: CACHE_WORDS - 1], cache_g [0: CACHE_WORDS - 1], cache_b [0: CACHE_WORDS - 1];
    reg [11: 0] tags [0: CACHE_SLOTS - 1];
    reg [4: 0] burst_index;
    reg [127: 0] cached_r, cached_g, cached_b;
    wire [2: 0] first_slot = bank_sample ? 3'd3: 3'd0;
    wire [20: 0] ar = addresses [first_slot], ag = addresses [first_slot + 1'b1], ab = addresses [first_slot + 2'd2];
    reg [CACHE_SLOTS - 1: 0] valid;
    reg [11: 0] skipped_pairs;
    reg bad;
    wire [2: 0] slot = { bank_sample, 1'b0 } + { 1'b0, bank_sample } + component;
    reg held_cache_field;
    wire [3: 0] cache_first = { 1'b0, first_slot } + ((SUPPORT_PANORAMA && held_cache_field) ? 4'd6: 4'd0);
    wire [3: 0] cache_slot = { 1'b0, slot } + ((SUPPORT_PANORAMA && held_cache_field) ? 4'd6: 4'd0);
    wire cache_field = SUPPORT_PANORAMA && held_cache_field;
    wire [20: 0] address = addresses [slot];
    wire [16: 0] word_address = address [20: 4];
    // Preserve the established bounded panorama mapping as an explicit display
    // compatibility policy. It is not claimed to be native Isevision framebuffer FIELD semantics.
    wire [16: 0] arena_pan = address_load + 17'd371;
    reg [16: 0] panorama_base, panorama_stride;
    wire panorama_field = ({ 1'b0, arena_pan } + { 9'd0, pair_index }) >= 18'd360;
    wire [16: 0] panorama_offset = panorama_base + { 8'd0, pair_index };
    wire [3: 0] panorama_segment = (copro [2] ? 4'd6: 4'd0) + (panorama_field ? 4'd3: 4'd0);
    wire [3: 0] panorama_next_segment = (copro [2] ? 4'd0: 4'd6) + (panorama_field ? 4'd3: 4'd0);
    wire [20: 0] panorama_address = { panorama_segment, 17'd0 } + { 4'd0, panorama_offset };
    wire [20: 0] panorama_next = { panorama_next_segment, 17'd0 } + { 4'd0, panorama_offset };
    wire [20: 0] ra, ga, ba, rn, gn, bn;
    wire [7: 0] line_copro;
    isevision_fb_karate_raster raster (.clk,.reset_n,.clear (1'b0),.frame_start (state == RESET_RASTER),
    .line_start (state == START_LINE),.line_end (state == END_LINE),.pair_step (state == ADVANCE || state == SKIP_PAIR || state == HIDDEN_PAIR),
    .copro (copro),.address_load,.loaded_field,
    .red_address (ra),.green_address (ga),.blue_address (ba),.red_next_address (rn),.green_next_address (gn),
    .blue_next_address (bn),
    .line_copro,.line_base (),.field_selected ());

    always @ (posedge clk) begin
        cached_r <= cache_r [{ cache_field, bank_sample, ar [8: 4] }];
        cached_g <= cache_g [{ cache_field, bank_sample, ag [8: 4] }];
        cached_b <= cache_b [{ cache_field, bank_sample, ab [8: 4] }];
        if (state == DATA && read_valid) case (component)
            0: cache_r [{ cache_field, bank_sample, burst_index }] <= read_data;
            1: cache_g [{ cache_field, bank_sample, burst_index }] <= read_data;
            2: cache_b [{ cache_field, bank_sample, burst_index }] <= read_data;
        endcase
    end
    assign request_ready = state == IDLE && enable;
    assign cmd_valid = state == COMMAND;
    assign cmd_write = 0;
    assign cmd_address = 32'h33000000 + { 11'd0, address [20: 9], 9'd0 };
    assign cmd_beats = 32;
    assign read_ready = state == DATA;
    // Two consecutive pixels per pair, opposite banks. Lores consumer uses even pixels.
    assign line_write = state == COMPOSE && ! bad;
    assign line_address = { held [0], pair_index, bank_sample };
    // SUPPORT_PANORAMA enables a registered pixel stage in the memory owner.
    // Use its fast cache readout for native rows too; an extra CONSUME cycle
    // per bank would miss the shortest 720p source-row service interval.
    assign line_data = SUPPORT_PANORAMA ? { cached_r [ar [3: 0] * 8 +: 8], cached_g [ag [3: 0] * 8 +: 8], cached_b [ab [3: 0] * 8 +: 8] }: colour;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            held_panorama <= 0;
            held_cache_field <= 0;
            panorama_base <= 0;
            panorama_stride <= 0;
            held_pairs <= 0;
            held_left <= 0;
            held_hidden <= 0;
            address_known <= 0;
            state <= IDLE;
            skipped_pairs <= 0;
            held <= 0;
            next_row <= 0;
            pair_index <= 0;
            component <= 0;
            bank_sample <= 0;
            colour <= 0;
            valid <= 0;
            burst_index <= 0;
            bad <= 0;
            request_done <= 0;
            reply <= 0;
            completed_lines <= 0;
            failed_lines <= 0;
        end
        else begin
            request_done <= 0;
            case (state)
                IDLE: if (request_valid && request_ready) begin
                    panorama_stride <= request [8: 0] * 17'd371;
                    held_panorama <= SUPPORT_PANORAMA && panorama_compatibility;
                    held <= request;
                    held_pairs <= pairs;
                    held_left <= left_pairs;
                    held_hidden <= hidden_line;
                    skipped_pairs <= 0;
                    pair_index <= 0;
                    component <= 0;
                    bank_sample <= 0;
                    if (request [8: 0] == 0) valid <= 0;
                    bad <= 0;
                    if (request [8: 0] >= 290 || pairs == 0 || pairs > 384 || left_pairs > 384 ||
                    (request [8: 0] != 0 && request [8: 0] != next_row) ||
                    (SUPPORT_PANORAMA && panorama_compatibility && (pairs != 368 || left_pairs != 0 || hidden_line || request [8: 0] >= 236 || arena_pan < 7 || arena_pan > 349))) begin
                        bad <= 1;
                        state <= FINISH;
                    end
                    else state <= request [8: 0] == 0 ? RESET_RASTER: START_LINE;
                end
                RESET_RASTER: begin
                    address_known <= 0;
                    state <= START_LINE;
                end
                START_LINE: begin
                    panorama_base <= 17'd750 + panorama_stride + arena_pan;
                    if (! copro [7]) address_known <= 1;
                    if (! held_panorama && ! held_hidden && ! address_known && copro [7]) begin
                        bad <= 1;
                        state <= FINISH;
                    end
                    else state <= held_hidden ? HIDDEN_PAIR: held_left != 0 ? SKIP_PAIR: ADDRESSES;
                end
                // Walk the same raster span without memory traffic so a hidden wrap
                // establishes the wrap column used by later visible rows.
                HIDDEN_PAIR: if (skipped_pairs == 12'd370) state <= END_LINE;
                else skipped_pairs <= skipped_pairs + 1'b1;
                SKIP_PAIR: if (skipped_pairs == { 3'd0, held_left } - 12'd1) state <= ADDRESSES;
                else skipped_pairs <= skipped_pairs + 1'b1;
                ADDRESSES: begin
                    held_cache_field <= held_panorama && panorama_field;
                    addresses [0] <= held_panorama ? panorama_address: ra;
                    addresses [1] <= held_panorama ? panorama_address + 21'h20000: ga;
                    addresses [2] <= held_panorama ? panorama_address + 21'h40000: ba;
                    addresses [3] <= held_panorama ? panorama_next: rn;
                    addresses [4] <= held_panorama ? panorama_next + 21'h20000: gn;
                    addresses [5] <= held_panorama ? panorama_next + 21'h40000: bn;
                    state <= LOOK;
                end
                LOOK: begin
                    if (ar >= 21'h180000 || ag >= 21'h180000 || ab >= 21'h180000) begin
                        bad <= 1;
                        state <= FINISH;
                    end
                    else if (! valid [cache_first] || tags [cache_first] != ar [20: 9]) begin
                        component <= 0;
                        state <= COMMAND;
                    end
                    else if (! valid [cache_first + 1'b1] || tags [cache_first + 1'b1] != ag [20: 9]) begin
                        component <= 1;
                        state <= COMMAND;
                    end
                    else if (! valid [cache_first + 2'd2] || tags [cache_first + 2'd2] != ab [20: 9]) begin
                        component <= 2;
                        state <= COMMAND;
                    end
                    else state <= SUPPORT_PANORAMA ? COMPOSE: CONSUME;
                end
                CONSUME: begin
                    colour <= { cached_r [ar [3: 0] * 8 +: 8], cached_g [ag [3: 0] * 8 +: 8], cached_b [ab [3: 0] * 8 +: 8] };
                    state <= COMPOSE;
                end
                COMMAND: if (cmd_ready) begin
                    burst_index <= 0;
                    state <= DATA;
                end
                DATA: if (read_valid) begin
                    if (burst_index == 31) state <= WAIT_DONE;
                    else burst_index <= burst_index + 1'b1;
                end
                WAIT_DONE: if (done) begin
                    if (error) begin
                        bad <= 1;
                        state <= FINISH;
                    end else begin
                        tags [cache_slot] <= word_address [16: 5];
                        valid [cache_slot] <= 1;
                        state <= LOOK;
                    end
                end
                COMPOSE: if (! bank_sample) begin
                    bank_sample <= 1;
                    state <= LOOK;
                end else begin
                    bank_sample <= 0;
                    state <= ADVANCE;
                end
                ADVANCE: if (pair_index == held_pairs - 1'b1) state <= END_LINE;
                else begin
                    pair_index <= pair_index + 1'b1;
                    state <= ADDRESSES;
                end
                END_LINE: begin
                    next_row <= held [8: 0] + 1'b1;
                    state <= FINISH;
                end
                FINISH: begin
                    request_done <= 1;
                    reply <= { ! bad, held };
                    if (bad) failed_lines <= failed_lines + 1'b1;
                    else completed_lines <= completed_lines + 1'b1;
                    state <= IDLE;
                end
            endcase
            if (state == DATA && done && error) begin
                bad <= 1;
                state <= FINISH;
            end
        end
    end
endmodule

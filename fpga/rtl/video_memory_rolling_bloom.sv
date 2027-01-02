// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Video memory and bloom scheduling
//
// Schedule captured video writes, display row reads and bloom work over the shared DDR
// interface. Keep a request active until its completion handshake, and preserve the ownership of
// each line buffer while a burst is outstanding.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Single-port frame store. All control/data ports are in mem_clk domain.
// BEGIN/DATA/END format: amiga_capture_packets. Display request stays stable
// until request_ready. Frame requests occur only at output vertical blank.
// Rolling weave reads alternate lines from two immutable field slots.

module video_memory_rolling_bloom # (parameter ADJUSTABLE = 0, DIAGNOSTIC = 0, LIGHT = 1, ROW_BITS = 10,
    MAX_FIELD_ROWS = 512) (
    input wire clk, reset_n, memory_ready,
    input wire bloom_enable, buffer_test, input wire [1: 0] bloom_strength, bloom_threshold,
    output wire bloom_write, output wire [9: 0] bloom_address, output wire [95: 0] bloom_data,
    output reg bloom_line_valid, output wire bloom_native_test,
    output reg [3: 0] bloom_status,
    output wire published, selected,
    input wire [191: 0] packet, input wire packet_valid, output wire packet_ready,
    input wire request_valid, request_frame, input wire [ROW_BITS - 1: 0] request_row, input wire request_bank,
    output wire request_ready, output reg request_done,
    output reg frame_valid, output reg [11: 0] frame_width,
    output reg [10: 0] frame_height, output reg [2: 0] frame_flags,
    output wire line_write, output wire [9: 0] line_address,
    output wire [127: 0] line_data, output reg line_valid, output reg fault,
    output wire cmd_valid, cmd_write, output wire [31: 0] cmd_address,
    output wire [8: 0] cmd_beats, input wire cmd_ready, done, error,
    output wire [127: 0] write_data, output wire [15: 0] write_byteenable,
    output wire write_valid, input wire write_ready,
    input wire [127: 0] read_data, input wire read_valid, output wire read_ready
    );
    localparam IDLE = 0, ALLOC_WAIT = 1, ALLOC_CHECK = 2, W_CMD = 3, W_DATA = 4,
    F_CMD = 5, F_DATA = 6, FRAME_WAIT = 7, FRAME_ACK = 8, R_CMD = 9, R_DATA = 10;
    reg [3: 0] state;
    localparam B_CMD = 11, B_DATA = 12, B_COPY = 13, B_COPY_END = 14;
    // Status of the last completed display descriptor, stable throughout a frame.
    // 0 off, 1 waiting, 2 rows supplied, 3 interlace, 4 size, 5 sample mismatch,
    // 6 row deadline, 7 memory error. Pixel-domain activity confirms actual display.
    reg [3: 0] bloom_status_work;
    // Bound native request blocking: suspend light lookahead between 32-beat bursts.
    reg background_pending;
    reg [31: 0] background_address;
    reg [9: 0] background_remaining;
    reg [8: 0] background_offset, background_burst;
    reg cap_bloom_ok;
    reg [7: 0] slot_bloom_ok;
    reg [1: 0] strength_frame, threshold_frame;
    reg bloom_start, bloom_selected, copy_pending;
    reg buffer_test_frame;
    reg [9: 0] bloom_copy_col, bloom_copy_col_q;
    reg bloom_copy_valid;
    wire bloom_fetch, bloom_row_ready, bloom_active;
    wire [9: 0] bloom_fetch_row;
    wire [23: 0] bloom_cache_rgb;
    reg [9: 0] bloom_row;
    // A descriptor restart resets the row worker on this same clock edge.
    // Do not accept its previous descriptor's pending fetch during that reset.
    // Latched at the descriptor boundary. Preserve native reads/copies while
    // suppressing the light-row worker and its lookahead reads in mode 5.
    wire worker_off = LIGHT && (DIAGNOSTIC == 5) && buffer_test_frame;
    wire diagnostic_row_ready = bloom_row_ready || worker_off;
    wire fetch_accept = ! worker_off && state == IDLE && ! request_valid && ! bloom_start && bloom_fetch && memory_ready;

    reg cap_begin, cap_finish, cap_abort, display_boundary;
    wire cap_granted, pool_display_valid;
    wire [2: 0] cap_slot, display_even, display_odd;
    wire [11: 0] display_width;
    wire [10: 0] display_height;
    wire [2: 0] display_flags;
    wire [2: 0] read_slot = display_flags [0] && request_row [0] ? display_odd: display_even;
    wire [9: 0] read_row = display_flags [0] ? request_row [ROW_BITS - 1: 1]: request_row [9: 0];
    reg cap_parity, cap_phase_valid;
    reg [15: 0] cap_sequence;
    reg cap_active, cap_bad, has_write, fence_bad;
    reg [2: 0] cap_flags;
    reg [11: 0] pending_width;
    reg [10: 0] pending_height;
    reg [31: 0] address, last_address;
    reg [127: 0] data_hold, last_data;
    reg [15: 0] mask_hold, last_mask;
    reg [9: 0] remaining;
    reg [8: 0] burst, beat;
    reg [8: 0] line_offset;
    reg bank;
    // Each output bank retains its source row until overwritten. Tags are scoped
    // to one pinned display descriptor, so slot recycling cannot hit stale data.
    reg [1: 0] cached_valid;
    reg [ROW_BITS - 1: 0] cached_row [0: 1];

    function automatic [31: 0] base (input [2: 0] slot);
        base = 32'h30000000 + ({ 29'd0, slot } << 23);
    endfunction

    function automatic [127: 0] mask_bits (input [15: 0] mask);
        integer j;
        begin
            for (j = 0; j < 16; j = j + 1) mask_bits [j * 8 +: 8] = { 8 { mask [j] } };
        end
    endfunction
    video_field_pool pool (.clk,.reset_n,.capture_begin (cap_begin),
    .capture_finish (cap_finish),.capture_abort (cap_abort),.display_boundary,
    .width (pending_width),.height (pending_height),.flags (cap_flags),
    .parity (cap_parity),.phase_valid (cap_phase_valid),.field_sequence (cap_sequence),
    .capture_granted (cap_granted),.capture_slot (cap_slot),.display_valid (pool_display_valid),
    .display_even,.display_odd,.display_width,.display_height,.display_flags,.published,.selected);
    // Resuming a suspended worker burst wins over capture in IDLE. Do not
    // acknowledge a FIFO packet on that cycle: it would be popped without a write.
    wire resume_background = LIGHT && ! worker_off && background_pending;
    assign packet_ready = state == IDLE && ! request_valid && ! resume_background && (! bloom_fetch || worker_off) && memory_ready;
    assign request_ready = state == IDLE && memory_ready;
    assign cmd_valid = state == W_CMD || state == F_CMD || state == R_CMD || (state == B_CMD && (! LIGHT || ! request_valid));
    assign cmd_write = state == W_CMD;
    assign cmd_address = state == F_CMD ? last_address: address;
    assign cmd_beats = (state == R_CMD || state == B_CMD) ? burst: 9'd1;
    assign write_data = data_hold;
    assign write_byteenable = mask_hold;
    assign write_valid = state == W_DATA;
    assign read_ready = 1'b1;
    assign line_write = state == R_DATA && read_valid;
    assign line_address = { bank, line_offset + beat };
    assign line_data = read_data;
    integer k;
    wire [47: 0] light_current, light_next;
    wire [8: 0] light_column;
    wire light_done;
    reg copy_previous, compose_launched, compose_finished;
    reg [1: 0] bloom_cached_valid;
    assign bloom_native_test = ((DIAGNOSTIC == 3) || (DIAGNOSTIC == 4) || (DIAGNOSTIC == 5)) && buffer_test_frame;
    wire direct_copy = LIGHT && ((DIAGNOSTIC == 2) || (DIAGNOSTIC == 3) || (DIAGNOSTIC == 4) || (DIAGNOSTIC == 5)) && buffer_test_frame;
    wire early_compose = LIGHT && ! direct_copy && state == R_CMD && copy_pending && line_offset == 0 && cmd_ready;

    always @ (posedge clk or negedge reset_n) if (! reset_n) copy_previous <= 0;
    else copy_previous <= state == B_COPY;
    generate if (LIGHT) begin: light
            bloom_light_rows # (.ADJUSTABLE (ADJUSTABLE)) rows (.strength (strength_frame),.threshold_select (threshold_frame),
            .clk,.reset_n,.start (bloom_start),.enable (bloom_selected && ! worker_off),
            .width (frame_width [11: 2]),.height (frame_height [9: 0]),
            .row_consumed (request_valid && request_ready && ! request_frame),.consumed_row (request_row [9: 0]),
            .fetch_request (bloom_fetch),.fetch_row (bloom_fetch_row),.fetch_accept,
            .fetch_valid (state == B_DATA && read_valid),.fetch_column (line_offset + beat),.fetch_rgb (read_data),
            .fetch_done (state == B_DATA && done && (error || remaining <= burst)),.fetch_error (error),
            .query_row (request_row [9: 0]),.row_ready (bloom_row_ready),.active (bloom_active),
            .cache_address ({ bloom_row [1: 0], light_column }),.cache_glow (light_current),.cache_next (light_next));
            wire compose_write;
            wire [9: 0] compose_address;
            wire [95: 0] compose_data;
            // Mirror each native DDR read into the same bloom output bank. No staging
            // RAM, pair assembly or limiter is used in direct-copy diagnostic mode.
            assign bloom_write = direct_copy ? (line_write && bloom_selected): compose_write;
            assign bloom_address = direct_copy ? line_address: compose_address;
            assign bloom_data = direct_copy ? { line_data [119: 96], line_data [87: 64], line_data [55: 32], line_data [23: 0] }: compose_data;
            bloom_light_compose # (.DIAGNOSTIC (DIAGNOSTIC)) compose (.buffer_test (buffer_test_frame),.clk,
            .reset_n,.start (! direct_copy && (early_compose || (state == B_COPY && ! copy_previous && ! compose_launched))),
            .streaming (early_compose),.width (frame_width),.bank,
            .native_write (line_write),.native_address (line_address),.native_data (line_data),
            .glow_column (light_column),.glow_current (light_current),.glow_next (light_next),
            .write_enable (compose_write),.write_address (compose_address),.write_data (compose_data),.done (light_done));
        end else begin
// Unreachable alternative removed from the fixed release configuration.
end
    endgenerate

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            strength_frame <= 1;
            threshold_frame <= 1;
            buffer_test_frame <= 0;
            compose_launched <= 0;
            compose_finished <= 0;
            background_pending <= 0;
            background_address <= 0;
            background_remaining <= 0;
            background_offset <= 0;
            background_burst <= 0;
            bloom_status <= 1;
            bloom_status_work <= 1;
            bloom_line_valid <= 0;
            cap_bloom_ok <= 0;
            slot_bloom_ok <= 0;
            bloom_start <= 0;
            bloom_selected <= 0;
            copy_pending <= 0;
            bloom_copy_col <= 0;
            bloom_row <= 0;
            state <= IDLE;
            cap_begin <= 0;
            cap_finish <= 0;
            cap_abort <= 0;
            display_boundary <= 0;
            cap_active <= 0;
            cap_bad <= 0;
            has_write <= 0;
            fence_bad <= 0;
            cap_flags <= 0;
            address <= 0;
            last_address <= 0;
            data_hold <= 0;
            last_data <= 0;
            mask_hold <= 0;
            last_mask <= 0;
            remaining <= 0;
            burst <= 0;
            beat <= 0;
            line_offset <= 0;
            bank <= 0;
            request_done <= 0;
            frame_valid <= 0;
            frame_width <= 0;
            frame_height <= 0;
            frame_flags <= 0;
            line_valid <= 0;
            fault <= 0;
            pending_width <= 0;
            pending_height <= 0;
            cap_parity <= 0;
            cap_phase_valid <= 0;
            cap_sequence <= 0;
            bloom_cached_valid <= 0;
            cached_valid <= 0;
            cached_row [0] <= 0;
            cached_row [1] <= 0;
        end else begin
            cap_begin <= 0;
            cap_finish <= 0;
            cap_abort <= 0;
            display_boundary <= 0;
            request_done <= 0;
            bloom_start <= 0;
            if (early_compose) compose_launched <= 1;
            if (LIGHT && light_done) compose_finished <= 1;
            case (state)
                IDLE: begin
                    if (request_valid && request_ready) begin
                        compose_launched <= 0;
                        compose_finished <= 0;
                        line_valid <= 0;
                        bloom_line_valid <= 0;
                        copy_pending <= ! request_frame && bloom_selected && diagnostic_row_ready;
                        bloom_row <= request_row [9: 0];
                        bloom_copy_col <= 0;
                        bank <= request_bank;
                        if (request_frame) begin
                            display_boundary <= 1;
                            cached_valid <= 0;
                            bloom_cached_valid <= 0;
                            state <= FRAME_WAIT;
                        end
                        else if (pool_display_valid && request_row < display_height) begin
                            if (cached_valid [request_bank] && cached_row [request_bank] == request_row) begin
                                line_valid <= 1;
                                if (LIGHT && bloom_selected && bloom_cached_valid [request_bank]) begin
                                    request_done <= 1;
                                    bloom_line_valid <= 1;
                                end
                                else if (bloom_selected && diagnostic_row_ready) state <= B_COPY;
                                else begin
                                    request_done <= 1;
                                    bloom_selected <= 0;
                                    if (bloom_selected) bloom_status_work <= 6;
                                end
                            end else begin
                                cached_valid [request_bank] <= 0;
                                bloom_cached_valid [request_bank] <= 0;
                                cached_row [request_bank] <= request_row;
                                address <= base (read_slot) + ({ 22'd0, read_row } << 13);
                                remaining <= ({ 1'b0, display_width } + 13'd3) >> 2;
                                burst <= display_width > 1024 ? 9'd256: ((display_width + 12'd3) >> 2);
                                bank <= request_bank;
                                line_offset <= 0;
                                beat <= 0;
                                state <= R_CMD;
                            end
                        end else request_done <= 1;
                    end else if (resume_background) begin
                        address <= background_address;
                        remaining <= background_remaining;
                        line_offset <= background_offset;
                        burst <= background_burst;
                        beat <= 0;
                        background_pending <= 0;
                        state <= B_CMD;
                    end else if (fetch_accept) begin
                        address <= base (display_even) + ({ 22'd0, bloom_fetch_row } << 13);
                        remaining <= frame_width [11: 2];
                        burst <= LIGHT ? (frame_width > 128 ? 9'd32: frame_width [11: 2]): (frame_width > 1024 ? 9'd256: frame_width [11: 2]);
                        beat <= 0;
                        line_offset <= 0;
                        state <= B_CMD;
                    end else if (packet_valid && packet_ready) begin
                        case (packet [191: 190])
                            0: begin
                                cap_bloom_ok <= 1;
                                cap_abort <= cap_active;
                                cap_begin <= 1;
                                cap_active <= 0;
                                cap_bad <= 0;
                                has_write <= 0;
                                cap_flags <= packet [189: 187];
                                state <= ALLOC_WAIT;
                                cap_parity <= packet [150];
                                cap_phase_valid <= packet [149];
                                cap_sequence <= packet [148: 133];
                            end
                            1: if (cap_active && ! cap_bad) begin
                                if (packet [166: 151] != 16'hffff || (! LIGHT && (packet [23: 0] != packet [55: 32] || packet [23: 0] != packet [87: 64] || packet [23: 0] != packet [119: 96]))) cap_bloom_ok <= 0;
                                if (packet [189: 187] != cap_flags || packet [166: 151] == 0 || (cap_flags [0] && packet [185: 176] >= MAX_FIELD_ROWS)) cap_bad <= 1;
                                else begin
                                    address <= base (cap_slot) + ({ 22'd0, packet [185: 176] } << 13) + ({ 23'd0, packet [175: 167] } << 4);
                                    data_hold <= packet [127: 0];
                                    mask_hold <= packet [166: 151];
                                    state <= W_CMD;
                                end
                            end
                            2: if (cap_active) begin
                                if (cap_bad || packet [186] || ! has_write || packet [31: 0] == 0 || packet [31: 0] > 2048 ||
                                packet [63: 32] == 0 || packet [63: 32] > (cap_flags [0] ? MAX_FIELD_ROWS: 1024) || packet [189: 187] != cap_flags ||
                                (cap_flags [0] && ! cap_phase_valid)) begin
                                    cap_abort <= 1;
                                    cap_active <= 0;
                                end else begin
                                    pending_width <= packet [11: 0];
                                    pending_height <= packet [42: 32];
                                    fence_bad <= 0;
                                    state <= F_CMD;
                                end
                            end
                            default: begin
                                cap_bad <= 1;
                                fault <= 1;
                            end
                        endcase
                    end
                end
                ALLOC_WAIT: state <= ALLOC_CHECK;
                ALLOC_CHECK: begin
                    cap_active <= cap_granted;
                    state <= IDLE;
                end
                W_CMD: if (cmd_ready) state <= W_DATA;
                W_DATA: if (done) begin
                    if (error) begin
                        cap_bad <= 1;
                        fault <= 1;
                    end
                    else begin
                        has_write <= 1;
                        last_address <= address;
                        last_data <= data_hold;
                        last_mask <= mask_hold;
                    end
                    state <= IDLE;
                end
                F_CMD: if (cmd_ready) state <= F_DATA;
                F_DATA: begin
                    if (read_valid && ((read_data ^ last_data) & mask_bits (last_mask)) != 0) fence_bad <= 1;
                    if (done) begin
                        if (error || fence_bad) begin
                            cap_abort <= 1;
                            fault <= 1;
                        end
                        else begin
                            // The pool snapshots this completed field only after its visibility fence.
                            cap_finish <= 1;
                            slot_bloom_ok [cap_slot] <= cap_bloom_ok && ! cap_flags [0] && pending_width >= 64 && pending_width <= 1536 && pending_width [1: 0] == 0 && pending_height <= 320;
                        end
                        cap_active <= 0;
                        state <= IDLE;
                    end
                end
                FRAME_WAIT: state <= FRAME_ACK;
                FRAME_ACK: begin
                    strength_frame <= ADJUSTABLE ? bloom_strength: 2'd1;
                    threshold_frame <= ADJUSTABLE ? bloom_threshold: 2'd1;
                    buffer_test_frame <= DIAGNOSTIC && buffer_test;
                    background_pending <= 0;
                    bloom_status <= bloom_status_work;
                    if (! bloom_enable) bloom_status_work <= 0;
                    else if (! pool_display_valid) bloom_status_work <= 1;
                    else if (display_flags [0]) bloom_status_work <= 3;
                    else if (display_width < 64 || display_width > 1536 || display_width [1: 0] != 0 || display_height > 320) bloom_status_work <= 4;
                    else if (! slot_bloom_ok [display_even]) bloom_status_work <= 5;
                    else bloom_status_work <= 1;
                    bloom_selected <= bloom_enable && pool_display_valid && slot_bloom_ok [display_even] && ! display_flags [0];
                    bloom_start <= 1;
                    frame_valid <= pool_display_valid;
                    frame_width <= pool_display_valid ? display_width: 12'd0;
                    frame_height <= pool_display_valid ? display_height: 11'd0;
                    frame_flags <= pool_display_valid ? display_flags: 3'd0;
                    request_done <= 1;
                    state <= IDLE;
                end
                R_CMD: if (cmd_ready) begin
                    beat <= 0;
                    state <= R_DATA;
                end
                R_DATA: begin
                    if (read_valid) beat <= beat + 1'b1;
                    if (done) begin
                        if (error) begin
                            fault <= 1;
                            request_done <= 1;
                            line_valid <= 0;
                            state <= IDLE;
                            if (bloom_selected) bloom_status_work <= 7;
                            bloom_selected <= 0;
                        end
                        else if (remaining > burst) begin
                            remaining <= remaining - burst;
                            address <= address + ({ 23'd0, burst } << 4);
                            line_offset <= line_offset + burst;
                            burst <= remaining - burst > 256 ? 9'd256: remaining - burst;
                            state <= R_CMD;
                        end else begin
                            line_valid <= 1;
                            cached_valid [bank] <= 1;
                            if (copy_pending) state <= B_COPY;
                            else begin
                                request_done <= 1;
                                state <= IDLE;
                                bloom_selected <= 0;
                                if (bloom_selected) bloom_status_work <= 6;
                            end
                        end
                    end
                end
                B_CMD: if (LIGHT && request_valid) begin
                    background_address <= address;
                    background_remaining <= remaining;
                    background_offset <= line_offset;
                    background_burst <= burst;
                    background_pending <= 1;
                    state <= IDLE;
                end else if (cmd_ready) begin
                    beat <= 0;
                    state <= B_DATA;
                end
                B_DATA: begin
                    if (read_valid) beat <= beat + 1'b1;
                    if (done) begin
                        if (error) begin
                            bloom_selected <= 0;
                            bloom_status_work <= 7;
                            state <= IDLE;
                        end
                        else if (remaining > burst) begin
                            remaining <= remaining - burst;
                            address <= address + ({ 23'd0, burst } << 4);
                            line_offset <= line_offset + burst;
                            burst <= LIGHT ? (remaining - burst > 32 ? 9'd32: remaining - burst): (remaining - burst > 256 ? 9'd256: remaining - burst);
                            state <= B_CMD;
                        end else state <= IDLE;
                    end
                end
                B_COPY: begin
                    if (LIGHT) begin
                        if (direct_copy || light_done || compose_finished) state <= B_COPY_END;
                    end
                    else begin
// Unreachable alternative removed from the fixed release configuration.
end
                end
                B_COPY_END: begin
                    bloom_cached_valid [bank] <= 1;
                    bloom_status_work <= (DIAGNOSTIC && buffer_test_frame) ? ((DIAGNOSTIC == 5) ? 4'd15: (DIAGNOSTIC == 4) ? 4'd14: (DIAGNOSTIC == 3) ? 4'd13: (DIAGNOSTIC == 2) ? 4'd12: 4'd11): 4'd2;
                    request_done <= 1;
                    bloom_line_valid <= 1;
                    state <= IDLE;
                end
                default: begin
                    state <= IDLE;
                    fault <= 1;
                end
            endcase
        end
    end
endmodule

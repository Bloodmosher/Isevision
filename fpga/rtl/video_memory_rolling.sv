// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Regression reference for rolling video memory
//
// This retained module is used by the PAL-memory regression; it is not a second synthesized top-
// level system. The test checks field height and buffer addressing independently of the
// integrated bloom memory scheduler.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Single-port frame store. All control/data ports are in mem_clk domain.
// BEGIN/DATA/END format: amiga_capture_packets. Display request stays stable
// until request_ready. Frame requests occur only at output vertical blank.
// Rolling weave reads alternate lines from two immutable field slots.

module video_memory_rolling # (parameter ROW_BITS = 10, MAX_FIELD_ROWS = 512) (
    input wire clk, reset_n, memory_ready,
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
    assign packet_ready = state == IDLE && ! request_valid && memory_ready;
    assign request_ready = state == IDLE && memory_ready;
    assign cmd_valid = state == W_CMD || state == F_CMD || state == R_CMD;
    assign cmd_write = state == W_CMD;
    assign cmd_address = state == F_CMD ? last_address: address;
    assign cmd_beats = state == R_CMD ? burst: 9'd1;
    assign write_data = data_hold;
    assign write_byteenable = mask_hold;
    assign write_valid = state == W_DATA;
    assign read_ready = 1'b1;
    assign line_write = state == R_DATA && read_valid;
    assign line_address = { bank, line_offset + beat };
    assign line_data = read_data;
    integer k;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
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
            cached_valid <= 0;
            cached_row [0] <= 0;
            cached_row [1] <= 0;
        end else begin
            cap_begin <= 0;
            cap_finish <= 0;
            cap_abort <= 0;
            display_boundary <= 0;
            request_done <= 0;
            case (state)
                IDLE: begin
                    if (request_valid && request_ready) begin
                        line_valid <= 0;
                        if (request_frame) begin
                            display_boundary <= 1;
                            cached_valid <= 0;
                            state <= FRAME_WAIT;
                        end
                        else if (pool_display_valid && request_row < display_height) begin
                            if (cached_valid [request_bank] && cached_row [request_bank] == request_row) begin
                                line_valid <= 1;
                                request_done <= 1;
                            end else begin
                                cached_valid [request_bank] <= 0;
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
                    end else if (packet_valid && packet_ready) begin
                        case (packet [191: 190])
                            0: begin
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
                        end
                        cap_active <= 0;
                        state <= IDLE;
                    end
                end
                FRAME_WAIT: state <= FRAME_ACK;
                FRAME_ACK: begin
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
                        end
                        else if (remaining > burst) begin
                            remaining <= remaining - burst;
                            address <= address + ({ 23'd0, burst } << 4);
                            line_offset <= line_offset + burst;
                            burst <= remaining - burst > 256 ? 9'd256: remaining - burst;
                            state <= R_CMD;
                        end else begin
                            request_done <= 1;
                            line_valid <= 1;
                            cached_valid [bank] <= 1;
                            state <= IDLE;
                        end
                    end
                end
                default: begin
                    state <= IDLE;
                    fault <= 1;
                end
            endcase
        end
    end
endmodule

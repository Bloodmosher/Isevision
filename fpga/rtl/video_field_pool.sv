// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Captured field ownership
//
// Track which buffers are being written, complete and available to display. The display must
// never select the buffer currently being overwritten. Interlaced cadence requires preserving
// field identity alongside completion state.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Six field slots: displayed pair, newest ready pair, latest unpaired field,
// and capture. References may overlap; a slot is writable only if unreferenced.
// All ports are in mem_clk. Finish occurs only after the DDR visibility fence.

module video_field_pool (
    input wire clk, reset_n, capture_begin, capture_finish, capture_abort, display_boundary,
    input wire [11: 0] width, input wire [10: 0] height, input wire [2: 0] flags,
    input wire parity, phase_valid, input wire [15: 0] field_sequence,
    output reg capture_granted, output reg [2: 0] capture_slot,
    output reg display_valid, output reg [2: 0] display_even, display_odd,
    output reg [11: 0] display_width, output reg [10: 0] display_height,
    output reg [2: 0] display_flags,
    output wire published, selected
    );
    assign published = capture_finish && active && ! capture_abort && (! flags [0] || adjacent);
    assign selected = display_boundary && ready_valid;
    (* preserve, noprune *) reg [31: 0] published_count, repeat_count, skipped_count;
    reg [31: 0] ready_sequence, display_sequence;
    wire [31: 0] sequence_delta = ready_sequence - display_sequence;
    reg active, latest_valid, ready_valid;
    reg [2: 0] latest, ready_even, ready_odd;
    reg [11: 0] latest_width, ready_width;
    reg [10: 0] latest_height, ready_height;
    reg [2: 0] latest_flags, ready_flags;
    reg latest_parity;
    reg [15: 0] latest_sequence;
    reg [5: 0] used;
    integer choice, j;
    wire adjacent = latest_valid && phase_valid && latest_flags == flags &&
    latest_width == width && latest_parity != parity && field_sequence == latest_sequence + 16'd1 &&
    ({ 1'b0, height } <= { 1'b0, latest_height } + 12'd1) &&
    ({ 1'b0, latest_height } <= { 1'b0, height } + 12'd1);
    wire [10: 0] common_height = height < latest_height ? height: latest_height;

    always @ * begin
        used = 0;
        if (display_valid) begin
            used [display_even] = 1;
            used [display_odd] = 1;
        end
        if (ready_valid) begin
            used [ready_even] = 1;
            used [ready_odd] = 1;
        end
        if (latest_valid) used [latest] = 1;
        if (active) used [capture_slot] = 1;
        choice = - 1;
        for (j = 5; j >= 0; j = j - 1) if (! used [j]) choice = j;
    end

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            published_count <= 0;
            repeat_count <= 0;
            skipped_count <= 0;
            ready_sequence <= 0;
            display_sequence <= 0;
            active <= 0;
            latest_valid <= 0;
            ready_valid <= 0;
            capture_granted <= 0;
            capture_slot <= 0;
            display_valid <= 0;
            display_even <= 0;
            display_odd <= 0;
            display_width <= 0;
            display_height <= 0;
            display_flags <= 0;
            latest <= 0;
            ready_even <= 0;
            ready_odd <= 0;
            latest_width <= 0;
            ready_width <= 0;
            latest_height <= 0;
            ready_height <= 0;
            latest_flags <= 0;
            ready_flags <= 0;
            latest_parity <= 0;
            latest_sequence <= 0;
        end else begin
            capture_granted <= 0;
            if (published) begin
                published_count <= published_count + 1'b1;
                ready_sequence <= published_count + 1'b1;
            end
            if (selected) begin
                display_sequence <= ready_sequence;
                if (display_valid && display_flags == ready_flags && display_width == ready_width && display_height == ready_height) begin
                    if (sequence_delta == 0) repeat_count <= repeat_count + 1'b1;
                    else if (sequence_delta > 1) skipped_count <= skipped_count + sequence_delta - 1'b1;
                end
            end
            // Old ready descriptors remain immutable until replaced by another complete
            // picture. A concurrent finish is intentionally picked up next boundary.
            if (display_boundary && ready_valid) begin
                display_valid <= 1;
                display_even <= ready_even;
                display_odd <= ready_odd;
                display_width <= ready_width;
                display_height <= ready_height;
                display_flags <= ready_flags;
            end
            if (capture_abort) begin
                active <= 0;
                latest_valid <= 0;
            end
            else if (capture_finish && active) begin
                active <= 0;
                if (! flags [0]) begin
                    ready_valid <= 1;
                    ready_even <= capture_slot;
                    ready_odd <= capture_slot;
                    ready_width <= width;
                    ready_height <= height;
                    ready_flags <= flags;
                    latest_valid <= 0;
                end else begin
                    if (adjacent) begin
                        ready_valid <= 1;
                        ready_even <= parity ? latest: capture_slot;
                        ready_odd <= parity ? capture_slot: latest;
                        ready_width <= width;
                        ready_height <= common_height << 1;
                        ready_flags <= flags;
                    end
                    latest_valid <= phase_valid;
                    latest <= capture_slot;
                    latest_width <= width;
                    latest_height <= height;
                    latest_flags <= flags;
                    latest_parity <= parity;
                    latest_sequence <= field_sequence;
                end
            end
            if (capture_begin && (! active || capture_abort)) begin
                if (choice >= 0) begin
                    capture_slot <= choice [2: 0];
                    active <= 1;
                    capture_granted <= 1;
                end
                else begin
                    active <= 0;
                    latest_valid <= 0;
                end
            end
        end
    end
endmodule

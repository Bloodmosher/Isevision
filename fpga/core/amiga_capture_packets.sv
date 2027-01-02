// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Native capture and packed pixel records
//
// The native clock captures RGB together with PIXELSW, then packs samples into the DDR-facing
// stream. Width checks reject incomplete or inconsistent fields rather than publishing partially
// overwritten frames. Transparency is data attached to a pixel, not a test for a particular RGB
// color; valid black pixels therefore remain representable.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Source-clock packetizer. blank=1 means blanking, as in the original wiring.
// DATA: [185:176] row, [175:167] 128-bit beat, [166:151] byte mask,
//       [127:0] four XRGB pixels, first pixel in low bits.
// [191:190]: BEGIN=0, DATA=1, END=2. [189:187]: captured mode flags.
// END: [186] invalid, [63:32] active rows, [31:0] width.
// Feed a sufficiently deep asynchronous FIFO. The source cannot be stalled:
// on congestion reject the entire field; the next BEGIN resynchronizes DMA.

module amiga_capture_packets # (parameter USE_FRAME_PULSE = 0) (
    input wire clk, reset_n, enabled,
    input wire frame_start,
    input wire diag_clear, output wire [319: 0] diag_status,
    input wire [23: 0] rgb,
    input wire transparent,
    input wire blank, hsync_n, vsync_n,
    input wire [2: 0] mode_flags,
    output reg [191: 0] packet, output reg valid, input wire ready,
    output wire width_event, output wire [47: 0] width_detail,
    output reg [31: 0] rejected_fields
    );
    reg previous_vs, field_active, begin_pending, bad;
    reg [2: 0] field_flags;
    reg [11: 0] x, width;
    reg [10: 0] rows;
    reg [127: 0] pixels;
    wire available = ! valid || ready;
    wire vs_fall = USE_FRAME_PULSE ? frame_start: (previous_vs && ! vsync_n);
    wire active_pixel = ! blank && hsync_n && vsync_n;
    reg [127: 0] assembled;

    always @ * begin
        assembled = pixels;
        assembled [x [1: 0] * 32 +: 32] = { 7'd0, transparent, rgb };
    end

    function automatic [191: 0] data_packet (
        input [127: 0] data, input [15: 0] mask,
        input [10: 0] row, input [11: 0] position, input [2: 0] flags);
        reg [191: 0] p;
        begin
            p = 0;
            p [191: 190] = 1;
            p [189: 187] = flags;
            p [185: 176] = row [9: 0];
            p [175: 167] = position [10: 2];
            p [166: 151] = mask;
            p [127: 0] = data;
            data_packet = p;
        end
    endfunction

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            packet <= 0;
            valid <= 0;
            previous_vs <= 1;
            field_active <= 0;
            begin_pending <= 0;
            bad <= 0;
            field_flags <= 0;
            x <= 0;
            width <= 0;
            rows <= 0;
            pixels <= 0;
            rejected_fields <= 0;
        end else begin
            previous_vs <= vsync_n;
            if (valid && ready) valid <= 0;
            if (field_active && ! enabled) bad <= 1;
            if (vs_fall) begin
                if (field_active) begin
                    if (available) begin
                        packet <= 0;
                        packet [191: 190] <= 2;
                        packet [189: 187] <= field_flags;
                        packet [186] <= bad || x != 0 || width == 0 || rows == 0 || ! enabled;
                        packet [31: 0] <= { 20'd0, width };
                        packet [63: 32] <= { 21'd0, rows };
                        valid <= 1;
                    end
                    if (bad || x != 0 || width == 0 || rows == 0 || ! enabled || ! available)
                    rejected_fields <= rejected_fields + 1'b1;
                end
                field_active <= 0;
                begin_pending <= enabled;
                x <= 0;
                width <= 0;
                rows <= 0;
                pixels <= 0;
            end else if (begin_pending) begin
                begin_pending <= 0;
                bad <= 0;
                field_flags <= mode_flags;
                if (available && enabled) begin
                    packet <= 0;
                    packet [189: 187] <= mode_flags;
                    valid <= 1;
                    field_active <= 1;
                end else rejected_fields <= rejected_fields + 1'b1;
            end else if (field_active) begin
                if (active_pixel) begin
                    if (x >= 2048 || rows >= 1024) bad <= 1;
                    else begin
                        if (x [1: 0] == 3) begin
                            if (! bad && enabled) begin
                                if (available) begin
                                    packet <= data_packet (assembled, 16'hffff, rows, x, field_flags);
                                    valid <= 1;
                                end
                                else bad <= 1;
                            end
                            pixels <= 0;
                        end else pixels <= assembled;
                        x <= x + 1'b1;
                    end
                end else if (x != 0) begin
                    if (width == 0) width <= x;
                    else if (width != x) bad <= 1;
                    if (x [1: 0] != 0 && ! bad && enabled) begin
                        if (available) begin
                            packet <= data_packet (pixels, (16'hffff >> ((4 - { 1'b0, x [1: 0] }) * 4)), rows, x, field_flags);
                            valid <= 1;
                        end else bad <= 1;
                    end
                    if (rows < 1024) rows <= rows + 1'b1;
                    else bad <= 1;
                    x <= 0;
                    pixels <= 0;
                end
            end
            if (diag_clear) rejected_fields <= 0;
        end
    end

    // Diagnostic counters only. Reason flags accumulate for the current field;
    // multiple reasons can count for one rejected field. Clearing never resets
    // packetizer state, including its live bad/reason flags.
    reg [31: 0] diag_vs, diag_last, diag_min, diag_max;
    reg [31: 0] diag_width, diag_limit, diag_fifo, diag_enable, diag_empty, diag_partial;
    reg reason_width, reason_limit, reason_fifo, reason_enable;
    reg have_rows;
    assign width_event = field_active && ! vs_fall && ! begin_pending && ! active_pixel && x != 0 && width != 0 && width != x && ! reason_width;
    assign width_detail = { 5'd0, rows, 4'd0, width, 4'd0, x };
    assign diag_status = { diag_partial, diag_empty, diag_enable, diag_fifo, diag_limit, diag_width,
    diag_max, diag_min, diag_last, diag_vs };

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            diag_vs <= 0;
            diag_last <= 0;
            diag_min <= 0;
            diag_max <= 0;
            have_rows <= 0;
            diag_width <= 0;
            diag_limit <= 0;
            diag_fifo <= 0;
            diag_enable <= 0;
            diag_empty <= 0;
            diag_partial <= 0;
            reason_width <= 0;
            reason_limit <= 0;
            reason_fifo <= 0;
            reason_enable <= 0;
        end else begin
            if (field_active && ! enabled) reason_enable <= 1;
            if (vs_fall) begin
                diag_vs <= diag_vs + 1'b1;
                if (field_active) begin
                    diag_last <= { 21'd0, rows };
                    if (! have_rows || rows < diag_min) diag_min <= { 21'd0, rows };
                    if (! have_rows || rows > diag_max) diag_max <= { 21'd0, rows };
                    have_rows <= 1;
                    if (reason_width) diag_width <= diag_width + 1'b1;
                    if (reason_limit) diag_limit <= diag_limit + 1'b1;
                    if (reason_fifo || ! available) diag_fifo <= diag_fifo + 1'b1;
                    if (reason_enable || ! enabled) diag_enable <= diag_enable + 1'b1;
                    if (width == 0 || rows == 0) diag_empty <= diag_empty + 1'b1;
                    if (x != 0) diag_partial <= diag_partial + 1'b1;
                end
                reason_width <= 0;
                reason_limit <= 0;
                reason_fifo <= 0;
                reason_enable <= 0;
            end else if (begin_pending) begin
                reason_width <= 0;
                reason_limit <= 0;
                reason_fifo <= 0;
                reason_enable <= 0;
                if (! available) diag_fifo <= diag_fifo + 1'b1;
                if (! enabled) diag_enable <= diag_enable + 1'b1;
            end else if (field_active) begin
                if (active_pixel) begin
                    if (x >= 2048 || rows >= 1024) reason_limit <= 1;
                    else if (x [1: 0] == 3 && ! bad && enabled && ! available) reason_fifo <= 1;
                end else if (x != 0) begin
                    if (width != 0 && width != x) reason_width <= 1;
                    if (rows >= 1024) reason_limit <= 1;
                    if (x [1: 0] != 0 && ! bad && enabled && ! available) reason_fifo <= 1;
                end
            end
            if (diag_clear) begin
                diag_vs <= 0;
                diag_last <= 0;
                diag_min <= 0;
                diag_max <= 0;
                have_rows <= 0;
                diag_width <= 0;
                diag_limit <= 0;
                diag_fifo <= 0;
                diag_enable <= 0;
                diag_empty <= 0;
                diag_partial <= 0;
            end
        end
    end
endmodule

// Capture all source-synchronous pins together before any packetizer decision.
// The first bank has only register fanout. The second bank aligns RGB, blank,
// HS and VS with a registered falling-VS pulse. This is a fixed two-cycle
// pipeline, not independent asynchronous synchronizers on an RGB bus.

module video_capture_inputs (
    input wire clk, reset_n,
    input wire pixelsw_n_in, output reg transparent,
    input wire [23: 0] rgb_in, input wire blank_in, hs_in, vs_in, tag_hs_in,
    output wire [23: 0] rgb, output wire blank, hs, vs, tag_hs,
    output reg frame_start
    );
    (* preserve, altera_attribute = "-name DONT_MERGE_REGISTER ON; -name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [27: 0] input_sample;
    (* preserve, altera_attribute = "-name DONT_MERGE_REGISTER ON; -name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [27: 0] aligned_sample;
    // Sample the hardware key (high selects Isevision framebuffer) on the SAME edge and two-stage
    // latency as RGB. The FPGA never drives PIXELSW.
    (* preserve, altera_attribute = "-name DONT_MERGE_REGISTER ON; -name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg pixelsw_sample;

    always @ (posedge clk or negedge reset_n)
    if (! reset_n) begin
        pixelsw_sample <= 1'b0;
        transparent <= 1'b0;
    end
    else begin
        pixelsw_sample <= pixelsw_n_in;
        transparent <= pixelsw_sample;
    end
    // CBF1: pair rising RGB/sync with the following falling BLANK.

    always @ (negedge clk or negedge reset_n)
    if (! reset_n) input_sample [3] <= 1'b1;
    else input_sample [3] <= blank_in;
    // Bit order: RGB[27:4], blank[3], HS[2], VS[1], tag HS[0].
    assign { rgb, blank, hs, vs, tag_hs } = aligned_sample;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            { input_sample [27: 4], input_sample [2: 0] } <= 27'd7;
            aligned_sample <= 28'h000000f;
            frame_start <= 0;
        end
        else begin
            { input_sample [27: 4], input_sample [2: 0] } <= { rgb_in, hs_in, vs_in, tag_hs_in };
            aligned_sample <= input_sample;
            frame_start <= aligned_sample [1] && ! input_sample [1];
        end
    end
endmodule

// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// HDMI refresh matching
//
// Measure source cadence over multiple fields before programming the output PLL. This smooths
// measurement jitter and permits fine refresh adjustment without moving the source sampling
// origin. Loss of input, stale publication and mode changes invalidate old measurements. The PLL
// update handshake must complete before another frequency request is sent.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Ref-domain frequency estimator and slow phase guard. All arithmetic is RTL.
// Fpixel/Fref = Htotal*1125*WINDOW/sum(field_ticks).
// PLL multiplier (M.K32) = Fpixel/Fref * C, with N=1 and C=3.

module video_rate_match # (parameter WINDOW_LOG2 = 6) (
    input wire clk, reset_n, mode_locked, observation_valid,
    input wire [3: 0] mode_flags, input wire [31: 0] field_ticks,
    input wire published, selected, output_available,
    input wire program_busy, program_done, program_fault,
    input wire diag_clear, output reg [31: 0] late_starts,
    output reg program_start, output reg [39: 0] multiplier,
    output reg run, output reg range_fault,
    output reg [31: 0] average_ticks, output reg [31: 0] selection_age
    );
    localparam COLLECT = 0, DIVIDE = 1, ADJUST = 2, ISSUE = 3;
    // Correspond to 140 and 156 MHz with 50 MHz reference and C=3.
    localparam [39: 0] MIN_MULT = 40'd36077725286, MAX_MULT = 40'd40200893890;
    localparam [63: 0] PAL_NUM = (64'd2640 * 1125 * 3) << (32 + WINDOW_LOG2);
    localparam [63: 0] HIGHGFX_NUM = (64'd2400 * 1125 * 3) << (32 + WINDOW_LOG2);
    localparam [63: 0] HD720_NUM = (64'd2800 * 1125 * 3) << (32 + WINDOW_LOG2);
    localparam [63: 0] XTREME_NUM = (64'd3800 * 1125 * 3) << (32 + WINDOW_LOG2);
    localparam [63: 0] NTSC_NUM = (64'd2200 * 1125 * 3) << (32 + WINDOW_LOG2);
    reg [1: 0] state;
    reg [3: 0] flags;
    reg [WINDOW_LOG2 - 1: 0] count;
    reg [31: 0] sum, denominator;
    reg [63: 0] quotient;
    reg [32: 0] remainder;
    reg [5: 0] bit_count;
    wire [32: 0] trial = { remainder [31: 0], quotient [63] };
    wire take_bit = trial >= { 1'b0, denominator };
    reg configured, pending_valid, publication_seen, phase_valid;
    reg [31: 0] publication_age;
    reg [39: 0] applied, candidate;
    wire [39: 0] difference = candidate > applied ? candidate - applied: applied - candidate;
    (* preserve, noprune *) reg [31: 0] update_count;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= COLLECT;
            flags <= 0;
            count <= 0;
            sum <= 0;
            denominator <= 1;
            quotient <= 0;
            remainder <= 0;
            bit_count <= 0;
            configured <= 0;
            pending_valid <= 0;
            publication_seen <= 0;
            phase_valid <= 0;
            publication_age <= 0;
            selection_age <= 0;
            applied <= 0;
            candidate <= 0;
            multiplier <= 0;
            program_start <= 0;
            run <= 0;
            average_ticks <= 0;
            range_fault <= 0;
            update_count <= 0;
            late_starts <= 0;
        end else begin
            program_start <= 0;
            if (published) begin
                publication_age <= 0;
                publication_seen <= 1;
            end
            else if (publication_age != 32'hffffffff) publication_age <= publication_age + 1'b1;
            if (selected && run && publication_seen) begin
                selection_age <= publication_age;
                phase_valid <= 1;
            end
            if (program_done && pending_valid) begin
                configured <= 1;
                applied <= multiplier;
                pending_valid <= 0;
                update_count <= update_count + 1'b1;
            end
            // Start only after the HDMI setup is done, midway between publications.
            // Descriptor selection is at line 1080, about 0.46 field after publication.
            if (! output_available || program_fault) begin
                run <= 0;
                phase_valid <= 0;
            end
            else if (configured && publication_seen && ! published && average_ticks != 0 && publication_age >= (average_ticks >> 1)) begin
                // A missed midpoint must not strand HDMI after capture stops publishing.
                // Fresh publications retain the original half-field startup delay.
                run <= 1;
                if (! run && publication_age > (average_ticks >> 1) && late_starts != 32'hffffffff)
                late_starts <= late_starts + 1'b1;
            end
            if (diag_clear) late_starts <= 0;
            if (! mode_locked || mode_flags != flags) begin
                flags <= mode_flags;
                state <= COLLECT;
                count <= 0;
                sum <= 0;
                configured <= 0;
                pending_valid <= 0;
                run <= 0;
                publication_seen <= 0;
                phase_valid <= 0;
                range_fault <= 0;
            end else case (state)
                COLLECT: if (observation_valid) begin
                    // Reject a truncated field or unsupported clock before accumulating it.
                    if (field_ticks < 700000 || field_ticks > (flags [3: 1] == 3'b110 ? 1550000: 1200000)) begin
                        count <= 0;
                        sum <= 0;
                    end
                    else if (& count) begin
                        denominator <= sum + field_ticks;
                        average_ticks <= (sum + field_ticks) >> WINDOW_LOG2;
                        quotient <= flags [3: 1] == 3'b110 ? XTREME_NUM: (flags [2] ? PAL_NUM: (flags [3] ? (flags [1] ? HIGHGFX_NUM: HD720_NUM): NTSC_NUM));
                        remainder <= 0;
                        bit_count <= 0;
                        sum <= 0;
                        count <= 0;
                        state <= DIVIDE;
                    end else begin
                        sum <= sum + field_ticks;
                        count <= count + 1'b1;
                    end
                end
                DIVIDE: begin
                    remainder <= take_bit ? trial - { 1'b0, denominator }: trial;
                    quotient <= { quotient [62: 0], take_bit };
                    if (bit_count == 63) state <= ADJUST;
                    else bit_count <= bit_count + 1'b1;
                end
                ADJUST: begin
                    // +/- ~20 ppm only outside the safe middle half of a field. This
                    // steers phase gradually; it never resets an active raster or DDR.
                    if (run && phase_valid && selection_age < (average_ticks >> 2)) candidate <= quotient [39: 0] - 40'd750000;
                    else if (run && phase_valid && selection_age > ((average_ticks >> 1) + (average_ticks >> 2))) candidate <= quotient [39: 0] + 40'd750000;
                    else candidate <= quotient [39: 0];
                    if (quotient < MIN_MULT || quotient > MAX_MULT) begin
                        range_fault <= 1;
                        state <= COLLECT;
                    end
                    else state <= ISSUE;
                end
                ISSUE: if (! program_busy && ! program_start) begin
                    if (candidate < MIN_MULT || candidate > MAX_MULT) begin
                        range_fault <= 1;
                        state <= COLLECT;
                    end
                    else begin
                        range_fault <= 0;
                        if (! configured || difference > 4096) begin
                            multiplier <= candidate;
                            program_start <= 1;
                            pending_valid <= 1;
                        end
                        state <= COLLECT;
                    end
                end
            endcase
        end
    end
endmodule

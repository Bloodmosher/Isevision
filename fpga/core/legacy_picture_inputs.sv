// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// ECS input sampling and stable viewport origin
//
// The 100 MHz memory clock observes inputs on both edges, giving a 5 ns observation grid. CDAC
// transitions select the phase used for the two RGB samples; PIXELSW travels in the same sample
// bank as RGB. sample_ce marks an actual source sample, not every FPGA cycle. Counting CDAC
// pairs fixes the horizontal viewport in source-clock coordinates and avoids the adjacent-pixel
// wobble caused by a fixed FPGA-cycle delay. First-stage input registers sample asynchronous
// pins; the following aligned stages remain fully timing constrained.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// UNI3: both-edge 100 MHz observation gives a 5 ns CDAC/RGB grid.
// Select RGB 25 and 60 ns after the observed CDAC transition.

module legacy_picture_inputs (
    input wire clk, reset_n, input wire [11: 0] rgb_in,
    input wire hs_in, vs_in, cdac_in, pal_in, pixelsw_in,
    output reg field_pal,
    output reg sample_ce, output reg [23: 0] rgb,
    output reg blank, hs, vs, frame_start, transparent,
    output reg clock_good, output wire [31: 0] phase_status
    );
    (* preserve, altera_attribute = "-name DONT_MERGE_REGISTER ON; -name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [15: 0] input_sample;
    (* preserve, altera_attribute = "-name DONT_MERGE_REGISTER ON; -name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [15: 0] aligned_sample;
    (* preserve, altera_attribute = "-name DONT_MERGE_REGISTER ON; -name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [13: 0] input_fall, aligned_fall;
    reg old_hs, old_vs, old_cdac, pending_frame, pair_active;
    // Falling-edge observations are 5 ns newer than the aligned rising bank.
    // Reset deasserts on a falling edge before enabling that input bank.
    reg [1: 0] fall_release;

    always @ (negedge clk or negedge reset_n)
    if (! reset_n) begin
        fall_release <= 0;
        input_fall <= 0;
    end
    else begin
        fall_release <= { fall_release [0], 1'b1 };
        if (fall_release [1]) input_fall <= { pixelsw_in, rgb_in, cdac_in };
        else input_fall <= 0;
    end
    // Saturating source-clock count fixes the viewport to a CDAC pair.
    // A fixed FPGA-clock delay could select adjacent pairs as phase drifted.
    reg [7: 0] line_pairs;
    reg [9: 0] line_number;
    reg [10: 0] pixel_count;
    reg have_line;
    reg [13: 0] edge_history;
    reg [5: 0] edge_age;
    reg [3: 0] good_edges;
    reg [2: 0] idle_tick;
    wire hfall = old_hs && ! aligned_sample [2];
    wire vfall = old_vs && ! aligned_sample [1];
    wire edge_rise = old_cdac != aligned_sample [0];
    wire edge_fall = aligned_sample [0] != aligned_fall [0];
    wire cdac_edge = edge_rise || edge_fall;
    // History is chronological in 5 ns steps, newest (falling) in bit 0.
    wire first_rise = edge_history [4], first_fall = edge_history [3];
    wire second_rise = edge_history [11], second_fall = edge_history [10];
    wire first_sample = first_rise || first_fall;
    wire second_sample = second_rise || second_fall;
    wire [11: 0] selected_rgb = (first_fall || second_fall) ? aligned_fall [12: 1]: aligned_sample [14: 3];
    // Sampling delay is a constant. No button, timer, or frame event can change it.
    assign phase_status = { 22'd0, clock_good, 1'b0, 4'd12, 4'd5 };

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            input_sample <= 15'd6;
            aligned_sample <= 15'd6;
            aligned_fall <= 0;
            old_hs <= 1;
            old_vs <= 1;
            old_cdac <= 0;
            pending_frame <= 0;
            pair_active <= 0;
            line_pairs <= 0;
            line_number <= 0;
            pixel_count <= 0;
            have_line <= 0;
            edge_history <= 0;
            edge_age <= 63;
            good_edges <= 0;
            clock_good <= 0;
            idle_tick <= 0;
            field_pal <= 0;
            sample_ce <= 0;
            rgb <= 0;
            transparent <= 0;
            blank <= 1;
            hs <= 1;
            vs <= 1;
            frame_start <= 0;
        end else begin
            // Retiming preserves the sampled pin bundle. Do not separately
            // synchronize PIXELSW: doing so could move transparency by a pixel.
            input_sample <= { pixelsw_in, rgb_in, hs_in, vs_in, cdac_in };
            aligned_sample <= input_sample;
            aligned_fall <= input_fall;
            old_hs <= aligned_sample [2];
            old_vs <= aligned_sample [1];
            old_cdac <= aligned_fall [0];
            edge_history <= { edge_history [11: 0], edge_rise, edge_fall };
            idle_tick <= idle_tick + 1'b1;
            sample_ce <= 0;
            frame_start <= 0;
            if (edge_age < 63) edge_age <= edge_age + 1'b1;
            if (cdac_edge) begin
                edge_age <= 0;
                // Measured CDAC half periods are 65..75 ns. Allow quantization/skew.
                if (edge_age >= 4 && edge_age <= 8) begin
                    if (good_edges < 8) good_edges <= good_edges + 1'b1;
                    if (good_edges >= 7) clock_good <= 1;
                end else begin
                    good_edges <= 0;
                    clock_good <= 0;
                end
            end else if (edge_age >= 31) begin
                good_edges <= 0;
                clock_good <= 0;
                edge_history <= 0;
            end
            // Freeze vertical geometry for the entire field.
            if (vfall) begin
                line_number <= 0;
                pending_frame <= 1;
                field_pal <= pal_in;
            end
            else if (hfall && line_number < 1023) line_number <= line_number + 1'b1;
            // An edge in the newer falling bank belongs after the HS observation.
            // Include it when both events arrive together instead of dropping it.
            if (hfall) begin
                line_pairs <= { 7'd0, clock_good && edge_fall };
                pixel_count <= 0;
                have_line <= 1;
            end
            else if (clock_good && cdac_edge && have_line && line_pairs != 255)
            line_pairs <= line_pairs + 1'b1;
            if (! clock_good || hfall || vfall) pair_active <= 0;
            // Emit exactly one source sample per selected phase. Nibble
            // replication maps each 4-bit channel to the common 8-bit range;
            // it is a representation change, not extra source color precision.
            if (clock_good && (first_sample || second_sample)) begin
                sample_ce <= 1;
                transparent <= (first_fall || second_fall) ? aligned_fall [13]: aligned_sample [15];
                rgb <= { selected_rgb [11: 8], selected_rgb [11: 8], selected_rgb [7: 4], selected_rgb [7: 4], selected_rgb [3: 0], selected_rgb [3: 0] };
                hs <= aligned_sample [2];
                vs <= aligned_sample [1];
                frame_start <= pending_frame || vfall;
                pending_frame <= 0;
                blank <= 1;
                // Start the viewport only on the first sample of a pair. The second
                // sample carries the same row membership but reads fresh RGB.
                if (first_sample) begin
                    pair_active <= 0;
                    if (! hfall && ! vfall && have_line && line_pairs >= 138 && line_number >= 16 && line_number < (field_pal ? 304: 256) && pixel_count < 1472 && aligned_sample [2: 1] == 2'b11) begin
                        blank <= 0;
                        pair_active <= 1;
                        pixel_count <= pixel_count + 1'b1;
                    end
                end else if (pair_active && ! hfall && ! vfall && aligned_sample [2: 1] == 2'b11) begin
                    blank <= 0;
                    pair_active <= 0;
                    pixel_count <= pixel_count + 1'b1;
                end
            end else if (! clock_good && idle_tick == 0) begin
                // Keep sync and frame termination alive if the external clock disappears.
                sample_ce <= 1;
                blank <= 1;
                hs <= aligned_sample [2];
                vs <= aligned_sample [1];
                frame_start <= pending_frame || vfall;
                pending_frame <= 0;
            end
        end
    end
endmodule

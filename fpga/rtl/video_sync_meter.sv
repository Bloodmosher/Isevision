// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Reference-clock timing measurement
//
// Synchronize external sync inputs into the reference-clock domain and measure line, field and
// phase intervals. These are measurements for classification, not the clock used to capture
// pixels. Signal-loss handling prevents stale measurements from remaining valid forever.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Syncs are active low. All outputs use the stable reference clock.
// RGB capture uses C280 separately; never synchronize the RGB bus bit by bit.

module video_sync_meter # (parameter integer REF_HZ = 50000000) (
    input logic clk, reset_n, hsync_n_async, vsync_n_async,
    output logic observation_valid, signal_lost,
    output logic [31: 0] line_ticks, field_ticks, vs_phase_ticks
    );
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    logic [2: 0] hs, vs;
    logic [31: 0] h_counter, v_counter;
    logic have_h, have_v;
    wire h_edge = hs [2] && ! hs [1];
    wire v_edge = vs [2] && ! vs [1];

    always_ff @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            hs <= '1;
            vs <= '1;
            h_counter <= 0;
            v_counter <= 0;
            have_h <= 0;
            have_v <= 0;
            observation_valid <= 0;
            signal_lost <= 1;
            line_ticks <= 0;
            field_ticks <= 0;
            vs_phase_ticks <= 0;
        end else begin
            hs <= { hs [1: 0], hsync_n_async };
            vs <= { vs [1: 0], vsync_n_async };
            observation_valid <= 0;
            if (h_counter < REF_HZ / 10) h_counter <= h_counter + 1;
            if (v_counter < REF_HZ / 10) v_counter <= v_counter + 1;
            if (h_edge) begin
                h_counter <= 0;
                have_h <= 1;
                if (have_h) line_ticks <= h_counter + 1;
            end
            if (v_edge) begin
                v_counter <= 0;
                have_v <= 1;
                field_ticks <= v_counter + 1;
                vs_phase_ticks <= h_edge ? 0: h_counter + 1;
                observation_valid <= have_h && have_v;
            end
            signal_lost <= ! have_h || ! have_v ||
            h_counter >= REF_HZ / 1000 || v_counter >= REF_HZ / 25;
            if (v_counter >= REF_HZ / 25) have_v <= 0;
            if (h_counter >= REF_HZ / 1000) have_h <= 0;
        end
    end
endmodule

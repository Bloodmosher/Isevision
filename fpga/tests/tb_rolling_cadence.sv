// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_rolling_cadence;
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0, capture_begin = 0, capture_finish = 0, capture_abort = 0, display_boundary = 0;
    reg parity = 0;
    reg [15: 0] field_sequence = 0;
    wire capture_granted, display_valid;
    wire [2: 0] capture_slot, display_even, display_odd, display_flags;
    wire [11: 0] display_width;
    wire [10: 0] display_height;
    video_field_pool pool (.clk,.reset_n,.capture_begin,.capture_finish,.capture_abort,.display_boundary,
    .width (12'd640),.height (11'd200),.flags (3'b001),.parity,.phase_valid (1'b1),.field_sequence,
    .capture_granted,.capture_slot,.display_valid,.display_even,.display_odd,.display_width,.display_height,
    .display_flags);
    integer slot_sequence [0: 5];

    task run (input integer output_period, input integer output_phase, input integer cycles);
        integer t, j, last_display, current_display, updates, repeats, skipped, even_seq, odd_seq;
        begin
            @ (negedge clk);
            reset_n = 0;
            capture_begin = 0;
            capture_finish = 0;
            display_boundary = 0;
            repeat (3) @ (negedge clk);
            reset_n = 1;
            for (j = 0; j < 6; j = j + 1) slot_sequence [j] = - 1;
            last_display = - 1;
            updates = 0;
            repeats = 0;
            skipped = 0;
            for (t = 0; t < cycles; t = t + 1) begin
                @ (negedge clk);
                capture_begin = t % 1000 == 0;
                capture_finish = t % 1000 == 20;
                field_sequence = t / 1000;
                parity = (t / 1000) % 2;
                display_boundary = t % output_period == output_phase;
                @ (posedge clk);
                # 1;
                if (capture_finish) slot_sequence [capture_slot] = t / 1000;
                if (display_boundary && display_valid) begin
                    even_seq = slot_sequence [display_even];
                    odd_seq = slot_sequence [display_odd];
                    if (even_seq % 2 != 0 || odd_seq % 2 != 1 ||
                    ! ((even_seq == odd_seq + 1) || (odd_seq == even_seq + 1))) $fatal (1, "non-adjacent displayed pair");
                    current_display = even_seq > odd_seq ? even_seq: odd_seq;
                    if (last_display >= 0) begin
                        if (current_display < last_display) $fatal (1, "backwards picture");
                        if (current_display == last_display) repeats = repeats + 1;
                        else begin
                            updates = updates + 1;
                            skipped = skipped + current_display - last_display - 1;
                        end
                    end
                    last_display = current_display;
                end
            end
            if (output_period == 1000 && (repeats || skipped)) $fatal (1, "equal-rate cadence failure");
            if (output_period > 1000 && (skipped == 0 || repeats != 0)) $fatal (1, "slow-output drift model");
            if (output_period < 1000 && (repeats == 0 || skipped != 0)) $fatal (1, "fast-output drift model");
            $display ("period=%0d phase=%0d: updates=%0d repeats=%0d skipped=%0d", output_period, output_phase,
            updates, repeats, skipped);
        end
    endtask
    initial begin
        run (1000, 0, 50000);
        run (1000, 20, 50000);
        run (1000, 21, 50000);
        run (1000, 22, 50000);
        run (1000, 500, 50000);
        run (1001, 500, 2100000);
        run (999, 500, 2100000);
        $display ("ROLLING CADENCE TESTS PASSED");
        $finish;
    end
endmodule

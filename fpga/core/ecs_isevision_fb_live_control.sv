// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// ECS control-word qualification
//
// Raster history and quiet/age counters advance only on sample_ce. Accepted-event outputs and
// the transaction receiver remain clocked every memory cycle. This distinction keeps a sparse
// source sample stream from stretching an event into several transactions.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Passive, edge-relative acquisition calibrated against the saved hardware trace.
// No memory writes. One candidate per early line; 320 lores symbols must validate.

module ecs_isevision_fb_live_control # (parameter integer ENABLE_GAME_CONTROL = 0) (
    input wire sample_ce, clk, reset_n, clear, hs, vs, input wire [23: 0] rgb,
    output wire accepted_pulse, output wire [19: 0] accepted_word,
    output wire [63: 0] failure_sample,
    output reg [255:0] sample_window,
    output wire [7:0] window_status,
    output wire [255: 0] status
    );
    reg old_hs, old_vs, seen_line, attempted, active;
    reg [15: 0] x, y, candidate_x, candidate_y, last_x, last_y;
    reg [6: 0] quiet;
    reg [10: 0] age;
    reg [31: 0] attempts, accepted, rejected, aborted, changes;
    reg [19: 0] last_word;
    reg have_word;
    wire hfall = sample_ce && old_hs && ! hs, vfall = sample_ce && old_vs && ! vs;
    wire acquire = sample_ce && seen_line && hs && ! hfall && ! vfall && ! clear && ! attempted &&
    y < 64 && x >= 128 && x < 768 && quiet == 64 && rgb == 24'h000011;
    wire start_window = sample_ce && active && age == 0;
    wire symbol_valid = sample_ce && active && age [1: 0] == 1 && age <= 1277;
    wire legacy_valid, legacy_error, qualified;
    wire control_valid, error;
    wire [19: 0] legacy_word;
    wire [19: 0] control_word;
    isevision_fb_transport_receiver # (.CLOCK_HIGH_START (0)) receiver (
    .clk,.reset_n,.frame_start (clear || hfall || vfall),.start_window,.symbol_valid,
    .window_kind (2'd0),.register_row (2'd0),.rgb,
    .control_valid (legacy_valid),.control_word (legacy_word),.error (legacy_error),.qualified,
    .byte_valid (),.data (),.byte_index (),.byte_kind (),.component_enables (),.field_select ());
    // King of Karate uses COLOR01=$067 markers over a 32-high/32-low
    // Copper clock. At the existing four-clock sample phase, a one has its
    // marker at symbol 0 and a zero at symbol 13. Validate every symbol of
    // one complete encoding; never mix legacy and game bits within a word.
    reg game_pulse, game_qualified, game_bad, game_zero, game_one;
    reg [19: 0] game_shift, game_word;
    wire [3: 0] game_slot = age [5: 2];
    wire [23: 0] game_background = game_slot < 8 ? 24'h000011: 24'h000000;
    wire match_zero = rgb == (game_slot == 13 ? 24'h006677: game_background);
    wire match_one = rgb == (game_slot == 0 ? 24'h006677: game_background);
    wire zero_ok = game_zero && match_zero, one_ok = game_one && match_one;
    wire [19: 0] game_next = { game_shift [18: 0], one_ok };
    // The A2000 trace places the zero marker one lores symbol later.
    // Track a second COMPLETE encoding (one at 1, zero at 14). A branch
    // remains disqualified for the rest of the word after any bad bit;
    // alignment cannot change between bits to rescue a malformed command.
    reg late_bad, late_zero, late_one;
    reg [19:0] late_shift;
    wire late_zero_ok = late_zero &&
        rgb == (game_slot == 14 ? 24'h006677 : game_background);
    wire late_one_ok = late_one &&
        rgb == (game_slot == 1 ? 24'h006677 : game_background);
    wire [19:0] late_next = {late_shift[18:0], late_one_ok};
    wire early_complete = !game_bad && (zero_ok ^ one_ok) && game_next[3:0] == 5;
    wire late_complete = !late_bad && (late_zero_ok ^ late_one_ok) && late_next[3:0] == 5;
    // Do not choose arbitrarily if competing encodings ever disagree.
    wire game_complete = (early_complete || late_complete) &&
        !(early_complete && late_complete && game_next != late_next);
    assign control_valid = legacy_valid || game_pulse;
    assign control_word = game_pulse ? game_word: legacy_word;
    assign error = legacy_error && ! game_pulse;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            game_pulse <= 0;
            game_qualified <= 0;
            game_bad <= 0;
            game_zero <= 1;
            game_one <= 1;
            game_shift <= 0;
            game_word <= 0;
            late_bad <= 0;
            late_zero <= 1;
            late_one <= 1;
            late_shift <= 0;
        end else begin
            game_pulse <= 0;
            if (clear || hfall || vfall || start_window) begin
                game_qualified <= 0;
                game_bad <= 0;
                game_zero <= 1;
                game_one <= 1;
                game_shift <= 0;
                late_bad <= 0;
                late_zero <= 1;
                late_one <= 1;
                late_shift <= 0;
            end else if (ENABLE_GAME_CONTROL && symbol_valid) begin
                game_zero <= zero_ok;
                game_one <= one_ok;
                late_zero <= late_zero_ok;
                late_one <= late_one_ok;
                if (game_slot == 15) begin
                    game_shift <= game_next;
                    late_shift <= late_next;
                    late_zero <= 1;
                    late_one <= 1;
                    if (!(late_zero_ok ^ late_one_ok)) late_bad <= 1;
                    game_zero <= 1;
                    game_one <= 1;
                    if (! (zero_ok ^ one_ok)) game_bad <= 1;
                    if (age == 1277 && game_complete) begin
                        game_word <= early_complete ? game_next : late_next;
                        game_pulse <= 1;
                        game_qualified <= 1;
                    end
                end
            end
        end
    end
    // Diagnostic-only first incompatible game symbol. Freeze until reset/clear
    // so repeated fields cannot erase the sample that first broke qualification.
    // Upper word: valid[31], raster row[26:11], source-sample age[10:0].
    reg failure_seen;
    reg [23:0] failure_rgb;
    reg [15:0] failure_row;
    reg [10:0] failure_age;
    assign failure_sample = {failure_seen, 4'd0, failure_row, failure_age,
                             8'd0, failure_rgb};
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            failure_seen <= 0;
            failure_rgb <= 0;
            failure_row <= 0;
            failure_age <= 0;
        end else if (clear) begin
            failure_seen <= 0;
            failure_rgb <= 0;
            failure_row <= 0;
            failure_age <= 0;
        end else if (ENABLE_GAME_CONTROL && symbol_valid && !failure_seen &&
                     !((!game_bad && (zero_ok || one_ok)) ||
                       (!late_bad && (late_zero_ok || late_one_ok)))) begin
            failure_seen <= 1;
            failure_rgb <= rgb;
            failure_row <= y;
            failure_age <= age;
        end
    end
    // ECD2 passive trace: 128 consecutive source samples, two bits each.
    // 0=black, 1=clock blue, 2=game marker, 3=any other RGB value.
    // Shift until the first mismatch, then retain 64 more samples and freeze.
    // Oldest is [255:254]. With status C0 the mismatch is sample index 63.
    // Before the candidate starts, absent history is represented by black.
    reg window_done;
    reg [6:0] post_samples;
    wire [1:0] sample_class = rgb == 24'h000000 ? 2'd0 :
                              rgb == 24'h000011 ? 2'd1 :
                              rgb == 24'h006677 ? 2'd2 : 2'd3;
    assign window_status = {window_done, post_samples};
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            sample_window <= 0;
            window_done <= 0;
            post_samples <= 0;
        end else if (clear) begin
            sample_window <= 0;
            window_done <= 0;
            post_samples <= 0;
        end else if (!window_done) begin
            if (acquire && !failure_seen) sample_window <= 0;
            if (sample_ce && active && !hfall && !vfall) begin
                sample_window <= {sample_window[253:0], sample_class};
                if (failure_seen) begin
                    post_samples <= post_samples + 1'b1;
                    if (post_samples == 63) window_done <= 1;
                end
            end
            // A line ending early freezes a shorter trace; the count makes
            // that distinguishable from the complete 64-sample tail.
            if (failure_seen && (hfall || vfall || !active)) window_done <= 1;
        end
    end
    assign accepted_pulse = control_valid && ! clear && ! hfall && ! vfall;
    assign accepted_word = control_word;
    assign status [31: 0] = { 28'd0, active, (qualified || game_qualified), have_word, 1'b0 };
    assign status [63: 32] = { 12'd0, last_word };
    assign status [95: 64] = accepted;
    assign status [127: 96] = rejected;
    assign status [159: 128] = attempts;
    assign status [191: 160] = aborted;
    assign status [223: 192] = { last_y, last_x };
    assign status [255: 224] = changes;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            old_hs <= 1;
            old_vs <= 1;
            seen_line <= 0;
            attempted <= 0;
            active <= 0;
            x <= 0;
            y <= 0;
            candidate_x <= 0;
            candidate_y <= 0;
            last_x <= 0;
            last_y <= 0;
            quiet <= 0;
            age <= 0;
            attempts <= 0;
            accepted <= 0;
            rejected <= 0;
            aborted <= 0;
            changes <= 0;
            last_word <= 0;
            have_word <= 0;
        end else begin
            if (sample_ce) begin
                old_hs <= hs;
                old_vs <= vs;
            end
            if (sample_ce && x != 65535) x <= x + 1'b1;
            if (sample_ce) begin
                if (rgb == 0) begin
                    if (quiet < 64) quiet <= quiet + 1'b1;
                end else quiet <= 0;
            end
            if (acquire) begin
                active <= 1;
                age <= 0;
                attempted <= 1;
                attempts <= attempts + 1'b1;
                candidate_x <= x;
                candidate_y <= y;
            end
            if (sample_ce && active) begin
                age <= age + 1'b1;
                if (age == 1278) active <= 0;
            end
            if (control_valid) begin
                accepted <= accepted + 1'b1;
                last_word <= control_word;
                have_word <= 1;
                last_x <= candidate_x;
                last_y <= candidate_y;
                if (have_word && last_word != control_word) changes <= changes + 1'b1;
            end
            if (error) rejected <= rejected + 1'b1;
            if (hfall || vfall) begin
                if (active) aborted <= aborted + 1'b1;
                active <= 0;
                attempted <= 0;
                quiet <= 0;
            end
            if (hfall) begin
                seen_line <= 1;
                x <= 0;
                if (y != 65535) y <= y + 1'b1;
            end
            if (vfall) y <= 0;
            if (clear) begin
                seen_line <= 0;
                active <= 0;
                attempted <= 0;
                quiet <= 0;
                age <= 0;
                attempts <= 0;
                accepted <= 0;
                rejected <= 0;
                aborted <= 0;
                changes <= 0;
                have_word <= 0;
                last_word <= 0;
                last_x <= 0;
                last_y <= 0;
            end
        end
    end
endmodule

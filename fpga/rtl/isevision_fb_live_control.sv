// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Control-word qualification
//
// Recognize control words in the live raster and issue a one-cycle accepted event. The accepted
// command drives subsequent packet interpretation. Diagnostic counters describe qualification
// and rejection without changing the encoded command values.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Passive, edge-relative acquisition calibrated against the saved hardware trace.
// No memory writes. One candidate per early line; 320 lores symbols must validate.

module isevision_fb_live_control # (parameter integer ENABLE_GAME_CONTROL = 0) (
    input wire clk, reset_n, clear, hs, vs, input wire [23: 0] rgb,
    output wire accepted_pulse, output wire [19: 0] accepted_word,
    output wire [255: 0] status
    );
    reg old_hs, old_vs, seen_line, attempted, active;
    reg [15: 0] x, y, candidate_x, candidate_y, last_x, last_y;
    reg [6: 0] quiet;
    reg [10: 0] age;
    reg [31: 0] attempts, accepted, rejected, aborted, changes;
    reg [19: 0] last_word;
    reg have_word;
    wire hfall = old_hs && ! hs, vfall = old_vs && ! vs;
    wire acquire = seen_line && hs && ! hfall && ! vfall && ! clear && ! attempted &&
    y < 64 && x >= 128 && x < 768 && quiet == 64 && rgb == 24'h000011;
    wire start_window = active && age == 0;
    wire symbol_valid = active && age [1: 0] == 1 && age <= 1277;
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
        end else begin
            game_pulse <= 0;
            if (clear || hfall || vfall || start_window) begin
                game_qualified <= 0;
                game_bad <= 0;
                game_zero <= 1;
                game_one <= 1;
                game_shift <= 0;
            end else if (ENABLE_GAME_CONTROL && symbol_valid) begin
                game_zero <= zero_ok;
                game_one <= one_ok;
                if (game_slot == 15) begin
                    game_shift <= game_next;
                    game_zero <= 1;
                    game_one <= 1;
                    if (! (zero_ok ^ one_ok)) game_bad <= 1;
                    if (age == 1277 && ! game_bad && (zero_ok ^ one_ok) && game_next [3: 0] == 5) begin
                        game_word <= game_next;
                        game_pulse <= 1;
                        game_qualified <= 1;
                    end
                end
            end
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
            old_hs <= hs;
            old_vs <= vs;
            if (x != 65535) x <= x + 1'b1;
            if (rgb == 0) begin
                if (quiet < 64) quiet <= quiet + 1'b1;
            end else quiet <= 0;
            if (acquire) begin
                active <= 1;
                age <= 0;
                attempted <= 1;
                attempts <= attempts + 1'b1;
                candidate_x <= x;
                candidate_y <= y;
            end
            if (active) begin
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

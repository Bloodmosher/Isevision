// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Button conditioning
//
// Synchronize and qualify the physical button before generating menu events. Mechanical
// transitions should produce one logical action rather than several rapid state changes.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// 50 MHz domain: synchronize, require stable edges, emit one event per press.

module video_menu_button # (parameter integer DEBOUNCE_CYCLES = 1000000, LONG_CYCLES = 40000000) (
    input wire clk, reset_n, button_n, output reg short_press, long_press
    );
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] button_sync;
    reg released, armed, long_sent, candidate;
    reg [$clog2 (DEBOUNCE_CYCLES + 1) - 1: 0] debounce;
    reg [$clog2 (LONG_CYCLES + 1) - 1: 0] held;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            button_sync <= 7;
            candidate <= 1;
            released <= 1;
            armed <= 0;
            long_sent <= 0;
            debounce <= 0;
            held <= 0;
            short_press <= 0;
            long_press <= 0;
        end
        else begin
            button_sync <= { button_sync [1: 0], button_n };
            short_press <= 0;
            long_press <= 0;
            // Count a stable candidate independently from the accepted level.
            if (button_sync [2] != candidate) begin
                candidate <= button_sync [2];
                debounce <= 0;
            end
            else if (debounce < DEBOUNCE_CYCLES - 1) debounce <= debounce + 1'b1;
            else begin
                if (candidate) armed <= 1;
                if (candidate != released) begin
                    released <= candidate;
                    if (candidate) begin
                        if (armed && ! long_sent) short_press <= 1;
                        long_sent <= 0;
                        held <= 0;
                    end else begin
                        held <= 0;
                        long_sent <= 0;
                    end
                end
            end
            if (! released && armed && ! long_sent && ! (candidate && debounce == DEBOUNCE_CYCLES - 1)) begin
                if (held == LONG_CYCLES - 1) begin
                    long_press <= 1;
                    long_sent <= 1;
                end
                else held <= held + 1'b1;
            end
        end
    end
endmodule

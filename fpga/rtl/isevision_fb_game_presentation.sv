// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Display policy selection
//
// Keep presentation choices separate from transport decoding. Policy affects how stored rows are
// displayed; it must not reinterpret packet bytes or create another competing receiver.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Live-game-only presentation lease. Static diagnostics intentionally bypass it.
// Completed publication renews the lease, not RGB/key colour or an unvalidated
// control word. With no fresh snapshots, release the desktop after eight output
// frames. This is a temporary lifecycle fallback, not a hardware disable command.

module isevision_fb_game_presentation # (parameter integer LEASE_FRAMES = 8) (
    input wire capture_reset_n, pixel_reset_n, capture_clk, renew, pixel_clk, frame_start, output_720,
    raw_de,
    input wire [11: 0] y,
    output reg active, output wire bottom_blank, output wire [31: 0] diagnostic_status
    );
    reg [23: 0] expiry_count;
    assign diagnostic_status = { expiry_count, 2'd0, pending, active, 4 ' (age) };
    reg renew_toggle;

    always @ (posedge capture_clk or negedge capture_reset_n)
    if (! capture_reset_n) renew_toggle <= 0;
    else if (renew) renew_toggle <= ! renew_toggle;
    (* preserve, altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED; -name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [2: 0] renew_sync;
    reg seen, pending;
    localparam AGE_BITS = $clog2 (LEASE_FRAMES + 1);
    reg [AGE_BITS - 1: 0] age;
    wire fresh = renew_sync [2] != seen;
    // Match the four-cycle scanout pipeline. Arena artwork is 234 source rows;
    // the next two rows are explicit black padding, not extra foreground area.
    // Clip only the bottom; retain intentional foreground scores above/alongside.
    reg [3: 0] bottom_pipe;
    wire below_art = raw_de && (y >= (output_720 ? 12'd708: 12'd1004));
    assign bottom_blank = active && bottom_pipe [3];

    always @ (posedge pixel_clk or negedge pixel_reset_n) begin
        if (! pixel_reset_n) begin
            expiry_count <= 0;
            renew_sync <= 0;
            seen <= 0;
            pending <= 0;
            age <= LEASE_FRAMES;
            active <= 0;
            bottom_pipe <= 0;
        end
        else begin
            renew_sync <= { renew_sync [1: 0], renew_toggle };
            seen <= renew_sync [2];
            bottom_pipe <= { bottom_pipe [2: 0], below_art };
            if (fresh) pending <= 1;
            if (frame_start) begin
                pending <= 0;
                if (fresh || pending) begin
                    age <= 0;
                    active <= 1;
                end
                else if (age < LEASE_FRAMES) begin
                    age <= age + 1'b1;
                    if (age == LEASE_FRAMES - 1) begin
                        active <= 0;
                        if (active) expiry_count <= expiry_count + 1'b1;
                    end
                end
            end
        end
    end
endmodule

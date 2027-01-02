// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Interlace field identity
//
// Field tags carry parity with the captured pixels. Interlaced output must weave complementary
// fields rather than infer parity from whichever field happened to arrive first after reset. PAL
// and NTSC differ in their raster geometry; those choices are made before publishing a complete
// field.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Tag BEGIN packets in the source-clock domain. Capture itself stays unchanged.
// [150]=field parity, [149]=valid phase, [148:133]=VS field_sequence (including lost fields).

module legacy_field_tags # (parameter SWAP_FIELDS = 0, PAL_SWAP_FIELDS = 0) (
    input wire clk, reset_n, hsync_n, vsync_n,
    input wire [191: 0] packet,
    output reg [191: 0] tagged_packet
    );
    reg previous_hs, previous_vs, have_line;
    reg [15: 0] h_ticks, line_ticks;
    reg parity, phase_valid;
    reg [15: 0] field_sequence;
    wire h_edge = previous_hs && ! hsync_n;
    wire v_edge = previous_vs && ! vsync_n;
    wire [16: 0] phase = h_edge ? 17'd0: { 1'b0, h_ticks } + 17'd1;
    wire near_line = phase < ({ 1'b0, line_ticks } >> 3) || phase > (({ 1'b0, line_ticks } * 7) >> 3);
    wire near_half = phase > (({ 1'b0, line_ticks } * 3) >> 3) && phase < (({ 1'b0, line_ticks } * 5) >> 3);

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            previous_hs <= 1;
            previous_vs <= 1;
            have_line <= 0;
            h_ticks <= 0;
            line_ticks <= 0;
            parity <= 0;
            phase_valid <= 0;
            field_sequence <= 0;
        end else begin
            previous_hs <= hsync_n;
            previous_vs <= vsync_n;
            if (h_ticks != 65535) h_ticks <= h_ticks + 1'b1;
            if (h_edge) begin
                line_ticks <= h_ticks + 1'b1;
                h_ticks <= 0;
                have_line <= 1;
            end
            if (v_edge) begin
                field_sequence <= field_sequence + 1'b1;
                parity <= near_half ^ SWAP_FIELDS;
                phase_valid <= have_line && line_ticks >= 8 && h_ticks != 65535 && (near_line || near_half);
            end
        end
    end

    always @ * begin
        tagged_packet = packet;
        if (packet [191: 190] == 0) begin
            // Optional hardware comparison: standard PAL lace only (flags 101).
            // HighGFX-50 also sets PAL but has high_scan=1, so is excluded.
            tagged_packet [150] = parity ^ (PAL_SWAP_FIELDS && packet [189: 187] == 3'b101);
            tagged_packet [149] = phase_valid;
            tagged_packet [148: 133] = field_sequence;
        end
    end
endmodule

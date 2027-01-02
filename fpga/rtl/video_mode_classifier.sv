// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Raster qualification and mode classification
//
// Cross-check measured line and field periods before accepting a mode. Refresh rate alone is not
// enough to distinguish unusual rasters. A stable classification supplies geometry and timing
// policy; transient or unsupported observations must not publish arbitrary buffer dimensions.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Input measurements are in a stable reference-clock domain, not C280 cycles.
// REF_HZ defaults to the board oscillator. Accept validated standard and HighGFX timing families.

module video_mode_classifier # (
    parameter integer REF_HZ = 50000000,
    parameter integer LOCK_FIELDS = 4
    ) (
    input logic clk, reset_n,
    input logic observation_valid,
    input logic [31: 0] line_ticks, field_ticks, vs_phase_ticks,
    input logic signal_lost,
    output logic locked, pal, high_scan, interlaced, highgfx,
    output logic mode_changed,
    output logic [31: 0] measured_field_ticks
    );
    logic candidate_valid, candidate_pal, candidate_high, candidate_interlace, candidate_highgfx;
    logic candidate_hd720, candidate_superplus, candidate_xtreme;
    logic [31: 0] previous_phase, phase_delta;
    logic have_phase;
    logic [3: 0] previous_candidate;
    integer stable_count;

    always_comb begin
        phase_delta = (vs_phase_ticks >= previous_phase) ?
        vs_phase_ticks - previous_phase: previous_phase - vs_phase_ticks;
        candidate_interlace = have_phase &&
        phase_delta > line_ticks / 4 && phase_delta < (line_ticks * 3) / 4;
        candidate_pal = field_ticks >= REF_HZ / 53 && field_ticks <= REF_HZ / 47;
        candidate_high = line_ticks >= REF_HZ / 34000 && line_ticks <= REF_HZ / 29000;
        candidate_valid =
        (candidate_pal || (field_ticks >= REF_HZ / 63 && field_ticks <= REF_HZ / 57)) &&
        (candidate_high || (line_ticks >= REF_HZ / 16500 && line_ticks <= REF_HZ / 15000));
        // HighGFX 40.5/40.6: ~20-22 kHz, ~50-55 fields/sec, ~404/412
        // lines per field. The 192-line logical mode is source scan-doubled.
        candidate_highgfx = line_ticks >= REF_HZ / 23000 && line_ticks <= REF_HZ / 19500 &&
        field_ticks >= REF_HZ / 57 && field_ticks <= REF_HZ / 48 &&
        field_ticks >= line_ticks * 390 && field_ticks <= line_ticks * 430;
        // HD720 40.3: TOTCLKS=0xc4, TOTROWS=0x17c. Approximately
        // 18 kHz / 47-48 fields/sec; 360 active rows per field in lace.
        candidate_hd720 = line_ticks >= REF_HZ / 18800 && line_ticks <= REF_HZ / 17200 &&
        field_ticks >= REF_HZ / 49 && field_ticks <= REF_HZ / 45 &&
        field_ticks >= line_ticks * 374 && field_ticks <= line_ticks * 386;
        // SuperPlus 40.5: PAL/NTSC oscillator defaults 232/228 clocks,
        // 316/322 total rows. Exclude standard PAL's 312/313-row fields.
        candidate_superplus = line_ticks >= REF_HZ / 16100 && line_ticks <= REF_HZ / 15000 &&
        field_ticks >= REF_HZ * 2 / 101 && field_ticks <= REF_HZ * 2 / 95 &&
        field_ticks >= line_ticks * 315 && field_ticks <= line_ticks * 324;
        // Xtreme 40.5: TOTROWS=532, TOTCLKS=192/194 (PAL/NTSC clock).
        // 512 active rows per field, approximately 18.5 kHz / 34.7 Hz.
        candidate_xtreme = line_ticks >= REF_HZ / 19200 && line_ticks <= REF_HZ / 18000 &&
        field_ticks >= REF_HZ / 36 && field_ticks <= REF_HZ / 33 &&
        field_ticks >= line_ticks * 526 && field_ticks <= line_ticks * 540;
        // Cross-check field length: do not classify unusual rasters by refresh alone.
        if (candidate_high)
        candidate_valid &= candidate_pal ?
        (field_ticks >= line_ticks * 570 && field_ticks <= line_ticks * 650):
        (field_ticks >= line_ticks * 480 && field_ticks <= line_ticks * 560);
        else
        candidate_valid &= candidate_pal ?
        (field_ticks >= line_ticks * 300 && field_ticks <= line_ticks * 325):
        (field_ticks >= line_ticks * 250 && field_ticks <= line_ticks * 275);
        if (candidate_highgfx) begin
            candidate_valid = 1;
            candidate_pal = (field_ticks >= REF_HZ / 52);
            candidate_high = 1;
        end
        if (candidate_superplus) begin
            candidate_valid = 1;
            candidate_highgfx = 1;
            candidate_pal = 1;
            candidate_high = 1;
        end
        if (candidate_hd720) begin
            candidate_valid = 1;
            candidate_highgfx = 1;
            candidate_pal = 0;
            candidate_high = 0;
        end
        if (candidate_xtreme) begin
            candidate_valid = 1;
            candidate_highgfx = 1;
            candidate_pal = 1;
            candidate_high = 0;
        end
        // Custom-family encoding: 10/11 HighGFX, 14/15 HighGFX50 or
        // SuperPlus, 8/9 HD720, 12/13 Xtreme. See metadata mapping below.
    end

    always_ff @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            locked <= 0;
            pal <= 0;
            high_scan <= 0;
            interlaced <= 0;
            highgfx <= 0;
            mode_changed <= 0;
            measured_field_ticks <= 0;
            previous_phase <= 0;
            have_phase <= 0;
            previous_candidate <= 0;
            stable_count <= 0;
        end else begin
            mode_changed <= 0;
            if (signal_lost) begin
                mode_changed <= locked;
                locked <= 0;
                stable_count <= 0;
                have_phase <= 0;
            end else if (observation_valid) begin
                previous_phase <= vs_phase_ticks;
                have_phase <= 1;
                if (! candidate_valid || ! have_phase) begin
                    mode_changed <= locked;
                    locked <= 0;
                    stable_count <= 0;
                end else if (previous_candidate !=
                { candidate_highgfx, candidate_pal, candidate_high, candidate_interlace }) begin
                    previous_candidate <= { candidate_highgfx, candidate_pal, candidate_high, candidate_interlace };
                    stable_count <= 1;
                    mode_changed <= locked;
                    locked <= 0;
                end else begin
                    if (stable_count < LOCK_FIELDS) stable_count <= stable_count + 1;
                    if (stable_count >= LOCK_FIELDS - 1) begin
                        mode_changed <= ! locked;
                        locked <= 1;
                        highgfx <= candidate_highgfx;
                        pal <= candidate_pal;
                        high_scan <= candidate_high;
                        interlaced <= candidate_interlace;
                        measured_field_ticks <= field_ticks;
                    end
                end
            end
        end
    end
endmodule

// Xtreme control flags 12/13 must not alias standard PAL parity flags 4/5.
// Keep the existing packet format and custom parity convention (6/7).

module video_capture_profile (input wire [3: 0] control_flags, output wire [2: 0] capture_flags);
    assign capture_flags = control_flags [3: 1] == 3'b110 ?
    { 2'b11, control_flags [0] }: control_flags [2: 0];
endmodule

// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_interlace # (parameter PAL = 0, PAL_CLOCK = 0);
    localparam ROWS = PAL ? 288: 240;
    localparam HT = PAL_CLOCK ? 6400: 6354;
    localparam FIELD_LINES = PAL ? 313: 263;
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0, hs_in = 1, vs_in = 1, cdac = 0;

    always # (PAL_CLOCK ? 70.4841: 69.8415) cdac = ~ cdac;
    integer ht = 0, lines = 0;
    reg [11: 0] source_rgb = 0;

    always @ (negedge clk) if (reset_n) begin
        if (ht == HT - 1) begin
            ht = 0;
            lines = lines + 1;
            source_rgb = lines;
        end else ht = ht + 1;
        hs_in = (ht >= 470);
    end
    reg [2: 0] mode = 0;
    wire ce, blank, hs, vs, fs, clock_good;
    wire [23: 0] rgb;
    wire [31: 0] phase_status;
    wire [191: 0] packet, tagged_packet;
    wire valid;
    wire [31: 0] rejects;
    legacy_picture_inputs front (.pal_in (PAL != 0),.field_pal (),.clk,.reset_n,.rgb_in (source_rgb),
    .hs_in,.vs_in,.cdac_in (cdac),.sample_ce (ce),.rgb,.blank,.hs,.vs,.frame_start (fs),.clock_good,
    .phase_status);
    legacy_capture_packets # (.USE_FRAME_PULSE (1)) capture (.clk,.reset_n,.enabled (clock_good),.sample_ce (ce),
    .frame_start (fs),.diag_clear (1'b0),.diag_status (),.rgb,.transparent (1'b0),.blank,.hsync_n (hs),
    .vsync_n (vs),.mode_flags (mode),.packet,.valid,.ready (1'b1),.width_event (),.width_detail (),.rejected_fields (rejects));
    legacy_field_tags tags (.clk,.reset_n,.hsync_n (hs),.vsync_n (vs),.packet,.tagged_packet (tagged_packet));
    reg cb = 0, cf = 0, ca = 0, db = 0;
    reg [2: 0] flags = 0;
    reg parity = 0, pv = 0;
    reg [15: 0] seq = 0;
    wire grant, dv, published, selected;
    wire [2: 0] slot, deven, dodd, df;
    wire [11: 0] dw;
    wire [10: 0] dh;
    video_field_pool pool (.clk,.reset_n,.capture_begin (cb),.capture_finish (cf),.capture_abort (ca),
    .display_boundary (db),.width (12'd1472),.height (11 ' (ROWS)),.flags,.parity,.phase_valid (pv),
    .field_sequence (seq),.capture_granted (grant),.capture_slot (slot),.display_valid (dv),.display_even (deven),
    .display_odd (dodd),.display_width (dw),.display_height (dh),.display_flags (df),.published,.selected);
    integer expected_line = 0, expected_parity = 0, completed = 0, woven = 0, progressive = 0, beat_count = 0, pub_count = 0;
    integer previous_seq = - 1;
    reg [2: 0] expected_mode = 0;

    function [23: 0] expand (input [11: 0] v);
        expand = { v [11: 8], v [11: 8], v [7: 4], v [7: 4], v [3: 0], v [3: 0] };
    endfunction

    always @ (posedge clk) begin
        cb <= 0;
        cf <= 0;
        ca <= 0;
        db <= cf;
        if (published) pub_count = pub_count + 1;
        if (reset_n && dv) begin
            if (dw != 1472 || dh != (df [0] ? 2 * ROWS: ROWS)) $fatal (1, "display dimensions");
            if (df [0]) woven = 1;
            else progressive = 1;
        end
        if (reset_n && valid) case (packet [191: 190])
            0: begin
                if (tagged_packet [189: 187] !== expected_mode || tagged_packet [150] !== expected_parity [0] || ! tagged_packet [149]) $fatal (1,
                "field tag flags=%d parity=%d phase=%d expected %d/%d", tagged_packet [189: 187], tagged_packet [150],
                tagged_packet [149], expected_mode, expected_parity);
                if (previous_seq >= 0 && tagged_packet [148: 133] !== ((previous_seq + 1) & 16'hffff)) $fatal (1,
                "sequence");
                previous_seq = tagged_packet [148: 133];
                flags <= tagged_packet [189: 187];
                parity <= tagged_packet [150];
                pv <= tagged_packet [149];
                seq <= tagged_packet [148: 133];
                cb <= 1;
                beat_count = 0;
            end
            1: begin
                if (packet [23: 0] !== expand (expected_line + packet [185: 176])) $fatal (1, "vertical alignment row=%d data=%h first=%d",
                packet [185: 176], packet [23: 0], expected_line);
                beat_count = beat_count + 1;
            end
            2: begin
                if (packet [186] || packet [31: 0] != 1472 || packet [63: 32] != ROWS || beat_count != 368 * ROWS) $fatal (1,
                "incomplete field %h beats %d", packet, beat_count);
                cf <= 1;
                completed = completed + 1;
            end
        endcase
    end
    // Start VS on a full or half line; retain 240 complete capture rows in both.

    task start_field (input integer lace, input integer half);
        begin
            while (ht != (half ? HT / 2: 0)) @ (posedge clk);
            // Termination of the prior field precedes BEGIN of this field.
            mode = (PAL ? 4: 0) | lace;
            expected_mode = mode;
            expected_parity = half;
            vs_in = 0;
            // Set the row oracle after the prior END, before this field's first DATA.
            # 1000;
            expected_line = lines + 16;
            repeat (3 * HT) @ (posedge clk);
            vs_in = 1;
            repeat ((FIELD_LINES - 4) * HT) @ (posedge clk);
        end
    endtask
    initial begin
        repeat (10) @ (negedge clk);
        reset_n = 1;
        repeat (2 * HT) @ (posedge clk);
        start_field (0, 0);
        start_field (1, 0);
        start_field (1, 1);
        start_field (1, 1);
        // repeated parity must not be mistaken for alternating
        start_field (1, 0);
        start_field (0, 0);
        start_field (1, 1);
        start_field (1, 0);
        start_field (0, 0);
        # 1000;
        if (completed != 8 || ! woven || ! progressive || rejects != 0 || pub_count != 5) $fatal (1, "summary completed=%d weave=%d prog=%d reject=%d publications=%d",
        completed, woven, progressive, rejects, pub_count);
        $display ("INTERLACE PASS: PAL=%0d PAL_CLOCK=%0d %0d aligned rows, %0d-line weave, repeated parity and mode transitions",
        PAL, PAL_CLOCK, ROWS, 2 * ROWS);
        $finish;
    end
    initial begin
        # 220000000;
        $fatal (1, "timeout");
    end
endmodule

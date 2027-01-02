// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_ecs_sampler_phase # (parameter PAL_CLOCK = 0, parameter integer PHASE_NS = 0);
    wire sample_ce;
    localparam real HALF = PAL_CLOCK ? 70.484: 69.842;
    reg cdac = 0;

    initial begin #(PHASE_NS); forever #(HALF) cdac = ~cdac; end
    wire [23: 0] sampled_rgb;
    wire sampled_hs, sampled_vs, clock_good;
    legacy_picture_inputs sampler (.clk,.reset_n,.rgb_in ({ rgb [23: 20], rgb [15: 12], rgb [7: 4] }),
    .hs_in (hs),.vs_in (vs),.cdac_in (cdac),.pixelsw_in (1'b0),.pal_in (PAL_CLOCK != 0),
    .sample_ce,.rgb (sampled_rgb),.hs (sampled_hs),.vs (sampled_vs),.clock_good,
    .blank (),.frame_start (),.field_pal (),.transparent (),.phase_status ());
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0, hs = 1, vs = 1, arm = 0;
    reg [23: 0] rgb = 0;
    wire start, byte_valid, finish, good, fault;
    wire [2: 0] kind;
    wire [19: 0] command;
    wire [16: 0] row_base;
    wire [7: 0] data;
    wire [31: 0] register_blocks, delivered, rejected, overruns;
    wire [4: 0] queued;
    reg ready = 1, source_done = 0;
    integer delay_left = 0;
    integer x_shift = 0;
    reg [8: 0] width = 368;
    wire [8: 0] row_bytes;
    wire cv;
    wire [19: 0] cw;
    reg synthetic = 0, synthetic_cv = 0;
    reg [19: 0] synthetic_word = 20'h01255;
    reg [15: 0] image_x = 285, first_row = 7;
    wire selected_cv = synthetic ? (synthetic_cv && sample_ce): cv;
    wire [19: 0] selected_word = synthetic ? synthetic_word: cw;
    reg [7: 0] palette [0: 770];
    reg [23: 0] image_palette [0: 15];
    wire [16: 0] expected_base = synthetic ? 17'd4824: 17'd743;
    wire [19: 0] expected_command = synthetic ? synthetic_word: 20'h1275;
    wire [9: 0] register_length = synthetic ? 10'd771: 10'd294;
    ecs_isevision_fb_live_control # (.ENABLE_GAME_CONTROL (1)) control_i (.sample_ce,.clk,.reset_n,.clear (1'b0),
    .hs (sampled_hs),.vs (sampled_vs),.rgb (sampled_rgb),
    .accepted_pulse (cv),.accepted_word (cw),.status ());
    ecs_isevision_fb_protocol_source # (.AUTO_HORIZONTAL (1)) dut (.sample_ce,.clk,.reset_n,.hs (sampled_hs),
    .vs (sampled_vs),.rgb (sampled_rgb),.control_valid (selected_cv),.control_word (selected_word),
    .timing_verified (1'b1),.register_x (16'd0),.image_x (16'd0),.image_first_row (first_row),
    .copro_first_row (16'd4),.image_rows (9'd1),.image_bytes (width),.payload_byte_origin (9'd0),
    .start,.kind,.command,.row_base,.row_bytes,.ready,.byte_valid,.data,.finish,.good,
    .source_done,.source_failed (1'b0),.source_fault (1'b0),.fault,.register_blocks,.queued,.delivered,
    .rejected,.overruns);
    reg [26: 0] samples [0: 14551], image_samples [0: 1818];
    reg [7: 0] expected [0: 293], image_expected [0: 367];
    integer reg_packets = 0, image_packets = 0, begins = 0, byte_count = 0;
    reg image_packet = 0;

    always @ (posedge clk) begin
        source_done <= 0;
        if (! reset_n) begin
            delay_left <= 0;
            ready <= 1;
        end else begin
            if (delay_left > 0) begin
                delay_left <= delay_left - 1;
                if (delay_left == 1) begin
                    source_done <= 1;
                    ready <= 1;
                end
            end
            if (start) begin
                ready <= 0;
                if (kind >= 2) begin
                    if (kind != 2 && kind != 3) $fatal (1, "unexpected publication");
                    delay_left <= 31;
                end else begin
                    image_packet = kind == 0;
                    byte_count = 0;
                    if (image_packet) begin
                        image_packets = image_packets + 1;
                        if (row_bytes !== width) $fatal (1, "runtime width lost");
                        // Candidate model only: address load -370 + three blank-line strides.
                        if (row_base !== expected_base) $fatal (1, "candidate native address %h", row_base);
                    end else reg_packets = reg_packets + 1;
                    if (command !== expected_command) $fatal (1, "wrong packet command");
                end
            end
            if (byte_valid) begin
                if (byte_count >= (image_packet ? width: register_length) || data !== (image_packet ? image_expected [byte_count]: (synthetic ? palette [byte_count]: expected [byte_count]))) $fatal (1,
                "native input byte mismatch");
                byte_count = byte_count + 1;
            end
            if (finish) begin
                if (! good || byte_count != (image_packet ? width: register_length)) $fatal (1, "bad packet end");
                delay_left <= 31;
            end
        end
    end

    task tick;
        begin
            # (HALF / 2);
        end
    endtask

    task replay;
        begin
            vs = 0;
            tick;
            vs = 1;
            tick;
            for (integer row = 0; row < 8; row = row + 1) begin
                hs = 0;
                rgb = 0;
                tick;
                for (integer x = 0; x < 1819; x = x + 1) begin
                    hs = samples [row * 1819 + x] [24];
                    vs = samples [row * 1819 + x] [25];
                    rgb = (x - x_shift >= 0 && x - x_shift < 1819) ? samples [row * 1819 + x - x_shift] [23: 0]: 0;
                    tick;
                end
            end
            hs = 0;
            rgb = 0;
            tick;
            hs = 1;
            repeat (1819) tick;
            hs = 0;
            tick;
            for (integer x = 0; x < 1819; x = x + 1) begin
                hs = image_samples [x] [24];
                vs = image_samples [x] [25];
                rgb = (x - x_shift >= 0 && x - x_shift < 1819) ? image_samples [x - x_shift] [23: 0]: 0;
                tick;
            end
            rgb = 0;
            repeat (1600) tick;
        end
    endtask

    function [23: 0] reg_rgb (input [3: 0] n);
        reg [11: 0] v;
        begin
            case (n)
                0: v = 'h000;
                1: v = 'h067;
                2: v = 'h06e;
                3: v = 'h06f;
                4: v = 'h0f6;
                5: v = 'h0f7;
                6: v = 'h0fe;
                7: v = 'h0ff;
                8: v = 'hf00;
                9: v = 'hf67;
                10: v = 'hf6e;
                11: v = 'hf6f;
                12: v = 'hff6;
                13: v = 'hff7;
                14: v = 'hffe;
                15: v = 'hfff;
            endcase
            reg_rgb = { v [11: 8], v [11: 8], v [7: 4], v [7: 4], v [3: 0], v [3: 0] };
        end
    endfunction

    task synthetic_field;
        integer idx, sym, span;
        reg [3: 0] nib;
        begin
            synthetic = 1;
            width = 320;
            image_x = 409;
            first_row = 18;
            vs = 0;
            rgb = 0;
            tick;
            vs = 1;
            tick;
            synthetic_cv = 1;
            tick;
            synthetic_cv = 0;
            tick;
            idx = 0;
            for (integer line_no = 1; line_no <= 18; line_no = line_no + 1) begin
                hs = 0;
                rgb = 0;
                tick;
                hs = 1;
                for (integer x = 0; x < 1819; x = x + 1) begin
                    rgb = 0;
                    span = line_no == 3 ? 1296: 1408;
                    // Explicit transmitted preambles, not application identifiers.
                    if (line_no <= 3 && x >= 320 + x_shift && x < 324 + x_shift) rgb = 24'hffffff;
                    if (line_no == 18 && x >= 392 + x_shift && x < 409 + x_shift) rgb = 24'h888899;
                    if (line_no <= 3 && x >= 337 + x_shift && x < 337 + x_shift + span) begin
                        sym = (x - 337 - x_shift) / 2;
                        if (sym % 8 < 2) nib = 15;
                        else if (sym % 2 == 0) nib = palette [idx] [7: 4];
                        else nib = palette [idx] [3: 0];
                        rgb = reg_rgb (nib);
                        if ((x - 337 - x_shift) % 2 == 1 && sym % 8 >= 3 && sym % 2 == 1) idx = idx + 1;
                    end
                    if (line_no == 18 && x >= 409 + x_shift && x < 409 + x_shift + 1280) begin
                        sym = (x - 409 - x_shift) / 2;
                        rgb = image_palette [sym % 2 == 0 ? image_expected [sym / 2] [7: 4]: image_expected [sym / 2] [3: 0]];
                    end
                    tick;
                end
            end
            rgb = 0;
            repeat (2000) tick;
        end
    endtask
    initial begin
        $readmemh ("tests/fixtures/karate_auto_trigger_20261222/raw_rows.hex", samples);
        $readmemh ("tests/fixtures/karate_auto_trigger_20261222/register_expected.hex", expected);
        $readmemh ("tests/fixtures/karate_image_trace_20261222/raw_row.hex", image_samples);
        $readmemh ("tests/fixtures/karate_image_trace_20261222/expected.hex", image_expected);
        $readmemh ("tests/fixtures/ovfit640/palette.hex", palette);
        $readmemh ("tests/fixtures/isevision_fb_karate/game_palette.hex", image_palette);
        repeat (10) tick;
        reset_n = 1;
        repeat (100) tick;
        for (integer shift = - 16; shift <= 24; shift = shift + 8) begin
            x_shift = shift;
            replay;
            if (fault || reg_packets != (shift + 16) / 8 + 1 || image_packets != (shift + 16) / 8 + 1 || queued || rejected || overruns) begin
            $display("DETAIL controls=%0d attempts=%0d bad_controls=%0d source_causes=%h first_pos=%h reason=%h rejection=%h", control_i.accepted, control_i.attempts, control_i.rejected, dut.causes, dut.first_position, dut.receiver_reason, dut.rejection_detail);
            $fatal (1, "physical sampler replay shift=%d fault=%b registers=%d images=%d rejected=%d", shift,
            fault, reg_packets, image_packets, rejected);
            end
        end
        $display ("ECS SAMPLER REPLAY PASS PAL_CLOCK=%0d: CDAC/RGB444 through dual-edge sampler, controls, shifted CoPro/image packets",
        PAL_CLOCK);
        $finish;
    end
    initial begin
        # 100000000;
        $fatal (1, "timeout");
    end
endmodule


// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_command_mask;
    reg ecs=0, hide=0;
    reg [10:0] row_number=0;
    integer machine, row_test;
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0, pixelsw_n_in = 0;
    reg [23: 0] rgb_in = 0;
    wire [23: 0] rgb;
    wire transparent;
    video_capture_inputs front (.clk,.reset_n,.pixelsw_n_in,.transparent,.rgb_in,.rgb,
    .blank_in (1'b0),.hs_in (1'b1),.vs_in (1'b1),.tag_hs_in (1'b1));
    reg [23: 0] expected_rgb = 0;
    reg expected_key = 0;
    integer i, j, packets_seen = 0;
    reg frame_start = 0, blank = 1, key = 0;
    reg [23: 0] pixel = 0;
    wire [191: 0] packet;
    wire valid;
    amiga_capture_packets # (.USE_FRAME_PULSE (1)) packets (.clk,.reset_n,.enabled (1'b1),.frame_start,
    .diag_clear (1'b0),.rgb (pixel),.transparent (key),.blank,.hsync_n (1'b1),.vsync_n (1'b1),
    .mode_flags (3'd0),.packet,.valid,.ready (1'b1));

    always @ (posedge clk) if (reset_n && valid && packet [191: 190] == 1) begin
        for (integer p = 0; p < 4; p = p + 1) if (packet [166 + p * 4]) begin
            if (packet [p * 32 +: 24] !== 24'h0044bb || packet [p * 32 + 24] !== ((packets_seen * 4 + p) % 2) || packet [p * 32 + 25 +: 7] !== 0)
            $fatal (1, "metadata packing beat %d lane %d %h", packets_seen, p, packet [p * 32 +: 32]);
        end
        packets_seen = packets_seen + 1;
    end
    reg [127: 0] buffer_data = 0, buffer_next_data = 0;
    wire lk, rk;
    wire [23: 0] nl, nr;
    video_scanout_filtered scaler (.ecs_capture(ecs),.hide_commands(hide),.clk,.reset_n,.buffer_data,.buffer_next_data,
    .native_left_transparent (lk),.native_right_transparent (rk),.native_left (nl),.native_right (nr),
    .enable (1'b0),.x (12'd0),.y (12'd0),.raw_de (1'b0),.raw_hs (1'b1),.raw_vs (1'b1),
    .completed (1'b0),.busy (1'b0),.reply (28'd0),.mode_flags (3'd0),.integer_mode (1'b0),.pixel_width (2'd0),
    .output_720 (1'b0));
    reg kl = 0, kr = 0;
    reg [23: 0] left = 24'h0044bb, right = 24'h000011;
    reg [7: 0] weight = 0;
    wire [23: 0] composed;
    isevision_fb_protocol_scanout # (.COMPOSE_PIPELINE (1)) mix (.clk,.reset_n,.native_left_transparent (kl),
    .native_right_transparent (kr),
    .native_left (left),.native_right (right),.native_weight (weight),.native_valid (1'b1),
    .frame_start (1'b0),.raw_de (1'b1),.x (12'd1),.source_x (11'd0),.source_y (row_number),.isevision_fb_origin_x (11'd0),
    .isevision_fb_origin_y (11'd0),
    .source_visible (1'b1),.isevision_fb_geometry_valid (1'b1),.ecs_capture(ecs),.hide_commands (hide),.display_pairs (9'd368),
    .display_rows (9'd236),
    .busy (1'b1),.completed (1'b0),.reply (44'd0),.buffer_data ({ 2'b11, 24'h208040 }),.other_data ({ 2'b11, 24'h208040 }),
    .rgb (composed));

    task check_mix (input [23: 0] expected);
        begin
            repeat (7) @ (negedge clk);
            if (composed !== expected) $fatal (1, "composite %h expected %h", composed, expected);
        end
    endtask
    initial begin
        # 20;
        reset_n = 1;
        // Alternating pin values and RGB must have identical latency, even when pin changes after rising edge.
        for (i = 0; i < 32; i = i + 1) begin
            @ (negedge clk);
            rgb_in = i;
            pixelsw_n_in = i [0];
            @ (posedge clk);
            # 1;
            if (rgb !== expected_rgb || transparent !== expected_key) $fatal (1, "front alignment");
            expected_rgb = i;
            expected_key = i [0];
            # 1;
            pixelsw_n_in = ! i [0];
        end
        @ (negedge clk);
        frame_start = 1;
        @ (negedge clk);
        frame_start = 0;
        repeat (3) @ (negedge clk);
        for (i = 0; i < 6; i = i + 1) begin
            blank = 0;
            pixel = 24'h0044bb;
            key = i [0];
            @ (negedge clk);
        end
        blank = 1;
        repeat (4) @ (negedge clk);
        if (packets_seen != 2) $fatal (1, "full and partial beats missing");
        // Every lane and cross-word adjacent endpoint carry their own transparency bit.
        for (j = 0; j < 4; j = j + 1) buffer_data [j * 32 +: 32] = { 7'd0, j [0], 24'h0044bb };
        buffer_next_data [31: 0] = { 7'd0, 1'b1, 24'habcdef };
        for (i = 0; i < 4; i = i + 1) begin
            case (i)
                0: begin
                    force scaler.lane = 0;
                    force scaler.right_select_p1 = 5'b00010;
                end
                1: begin
                    force scaler.lane = 1;
                    force scaler.right_select_p1 = 5'b00100;
                end
                2: begin
                    force scaler.lane = 2;
                    force scaler.right_select_p1 = 5'b01000;
                end
                3: begin
                    force scaler.lane = 3;
                    force scaler.right_select_p1 = 5'b10000;
                end
            endcase
            @ (posedge clk);
            # 1;
            if (lk !== i [0] || rk !== (i == 3 ? 1'b1: ! i [0])) $fatal (1, "endpoint metadata lane %d", i);
            @ (negedge clk);
        end
        force scaler.lane = 3;
        force scaler.right_select_p1 = 5'b01000;
        @ (posedge clk);
        # 1;
        if (lk !== 1 || rk !== 1 || nr !== 24'h0044bb) $fatal (1, "clamped endpoint");
        force mix.valid2 = 1;
        force mix.inside_left2 = 1;
        force mix.inside_right2 = 1;
        force mix.blank2 = 0;
        force mix.command2 = 0;
        kl = 0;
        kr = 0;
        weight = 0;
        check_mix (24'h0044bb);
        // Old key color must now be opaque.
        kl = 1;
        left = 24'habcdef;
        check_mix (24'h208040);
        // Arbitrary color can be transparent.
        kl = 0;
        kr = 1;
        left = 24'h406080;
        weight = 128;
        check_mix (24'h307060);
        // Select endpoints THEN interpolate.
        force mix.command2 = 1;
        kl = 0;
        kr = 0;
        check_mix (24'h208040);
        weight=0;
        release mix.command2;
        force scaler.enable=1;
        force scaler.request_allowed=1;
        force scaler.request_descriptor=0;
        force scaler.request_row=1;
        force scaler.send=0;
        force scaler.pending_frame=0;
        force scaler.pending_bank=0;
        force scaler.raw_de=1;
        for(machine=0;machine<2;machine=machine+1) begin
            ecs=machine;hide=1;
            for(row_test=0;row_test<10;row_test=row_test+1) begin
                row_number=row_test;
                force scaler.requested_row=row_number;
                force scaler.completed=0;
                repeat(2) @(negedge clk);
                force scaler.completed=1;
                repeat(7) @(negedge clk);
                if(scaler.command_pixels !== (row_test < (machine ? 7:5)))
                    $fatal(1,"native mask machine=%0d row=%0d",machine,row_test);
                check_mix(row_test < (machine ? 7:5) ? 24'h208040 : left);
            end
            row_number=2; hide=0;
            check_mix(left);
            if(scaler.command_pixels!==0) $fatal(1,"show commands ignored");
        end
        $display ("COMMAND MASK PASS: ECS rows 0..6, AGA rows 0..4, first picture row and show-commands toggle");
        $display ("PIXELSW PASS: pin/RGB alignment, full/partial DDR packing, all lanes, adjacent word, clamp, color independence, interpolation and command mask");
        $finish;
    end
    initial begin
        # 40000;
        $fatal (1, "timeout");
    end
endmodule

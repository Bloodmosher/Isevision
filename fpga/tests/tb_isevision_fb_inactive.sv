// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps
// Integration boundary test: the memory engine's display-enable output and
// scanout endpoints are controlled; the actual compositor and final mask run.

module tb_isevision_fb_inactive;
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0, frame_start = 0;
    wire mask;
    wire [23: 0] rgb;
    isevision_fb_protocol_pipeline # (.COMPOSE_PIPELINE (1)) dut (
    .reset_n,.capture_clk (clk),.memory_clk (clk),.pixel_clk (clk),.frame_start,
    .raw_de (1'b1),.x (12'd100),.y (12'd100),
    .native_left_transparent (1'b1),.native_right_transparent (1'b1),
    .native_left (24'haaaaaa),.native_right (24'haaaaaa),
    .native_weight (8'd0),.native_valid (1'b1),.rgb,.mask);
    wire [23: 0] presented = mask ? rgb: 24'haaaaaa;

    task boundary;
        begin
            @ (negedge clk);
            frame_start = 1;
            @ (negedge clk);
            frame_start = 0;
            repeat (12) @ (negedge clk);
        end
    endtask

    task check (input [23: 0] expected);
        begin
            if (presented !== expected) $fatal (1, "presentation got %h expected %h mask=%b", presented, expected,
            mask);
        end
    endtask
    initial begin
        force dut.enabled = 0;
        force dut.fault = 0;
        force dut.source_fault = 0;
        force dut.shared_scaler.scanout.valid2 = 1;
        force dut.shared_scaler.scanout.inside_left2 = 0;
        force dut.shared_scaler.scanout.inside_right2 = 0;
        force dut.shared_scaler.scanout.blank2 = 0;
        force dut.shared_scaler.scanout.command2 = 0;
        # 2;
        reset_n = 0;
        # 10;
        reset_n = 1;
        repeat (12) @ (negedge clk);
        boundary ();
        check (24'haaaaaa);
        // Workbench outside Isevision_framebuffer rectangle, key high.
        force dut.enabled = 1;
        repeat (12) @ (negedge clk);
        check (24'haaaaaa);
        // Do not change ownership halfway through a frame.
        boundary ();
        check (24'h000000);
        // Active game's keyed margins still black.
        force dut.shared_scaler.scanout.inside_left2 = 1;
        force dut.shared_scaler.scanout.inside_right2 = 1;
        force dut.shared_scaler.scanout.left2 = { 2'b11, 24'h208040 };
        force dut.shared_scaler.scanout.right2 = { 2'b11, 24'h208040 };
        repeat (12) @ (negedge clk);
        check (24'h208040);
        // Active background preserved.
        force dut.enabled = 0;
        repeat (12) @ (negedge clk);
        check (24'h208040);
        boundary ();
        check (24'haaaaaa);
        // Disable restores native, even with cached data.
        force dut.enabled = 1;
        repeat (12) @ (negedge clk);
        boundary ();
        check (24'h208040);
        force dut.fault = 1;
        repeat (12) @ (negedge clk);
        check (24'haaaaaa);
        force dut.fault = 0;
        repeat (12) @ (negedge clk);
        check (24'h208040);
        force dut.source_fault = 1;
        repeat (12) @ (negedge clk);
        check (24'haaaaaa);
        $display ("ISEVISION_FB INACTIVE PASS: native fallback, frame-boundary enable/disable, active margins/background, cached data, faults");
        $finish;
    end
    initial begin
        # 10000;
        $fatal (1, "timeout");
    end
endmodule

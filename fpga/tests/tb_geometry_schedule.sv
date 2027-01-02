// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_geometry_schedule;
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0, start = 0, output_720 = 0;
    reg [11: 0] width = 1472;
    reg [10: 0] height = 240;
    reg [1: 0] pixel_width = 0;
    wire [1: 0] shift;
    wire [3: 0] xs, ys;
    wire [11: 0] l, r, t, b;
    wire ready;
    video_integer_geometry # (.MULTI_OUTPUT (1)) dut (.clk,.reset_n,.start,.output_720,.width,.height,
    .pixel_width,.shift,.xscale (xs),.yscale (ys),.left (l),.right (r),.top (t),.bottom (b),.ready);
    integer ticks = 0, last_height_write = - 1000, checks = 0;
    reg [15: 0] previous_height = 0;

    always @ (posedge clk) begin
        ticks = ticks + 1;
        if (! reset_n) begin
            last_height_write = - 1000;
            previous_height = 0;
        end
        else begin
            if (! start && dut.state == 4) last_height_write = ticks;
            if (! start && dut.state == 6) begin
                if (ticks - last_height_write != 2 || dut.outh !== previous_height) $fatal (1, "height-to-bottom schedule");
                checks = checks + 1;
            end
            previous_height = dut.outh;
        end
    end
    integer i, j;
    initial begin
        # 12 reset_n = 1;
        for (i = 0; i < 1000; i = i + 1) begin
            @ (negedge clk);
            start = 1;
            width = $urandom_range (1, 4095);
            height = $urandom_range (1, 2047);
            pixel_width = $urandom_range (0, 3);
            @ (negedge clk);
            start = 0;
            for (j = 0; j < 25; j = j + 1) begin
                @ (negedge clk);
                output_720 = $urandom_range (0, 1);
                // Include aborted calculations and asynchronous resets.
                start = (i % 7 == 0 && j == 10);
                reset_n = ! (i % 11 == 0 && j == 8);
            end
            start = 0;
            reset_n = 1;
        end
        if (checks < 700) $fatal (1, "insufficient complete calculations");
        $display ("GEOMETRY SCHEDULE PASS: %0d completions, restarts, reset and live output-mode changes",
        checks);
        $finish;
    end
endmodule

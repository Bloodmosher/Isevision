// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_output_clock;
    reg clk = 0, pal_clk = 0, half_clk = 0;

    always # 10 clk = ~ clk;

    always # 3.2 pal_clk = ~ pal_clk;

    always # 6.4 half_clk = ~ half_clk;
    reg reset_n = 0;
    reg [4: 0] mode_flags = 0;
    wire clock_enable, select_ntsc, ready, pixel_clk;
    wire [4: 0] active_flags;
    video_clock_control # (.FLAGS_WIDTH (5),.OUTPUT_SELECT (1)) control (.clk,.reset_n,.plls_locked (1'b1),
    .mode_locked (1'b1),.mode_flags,.clock_enable,.select_ntsc,.ready,.active_flags);
    video_clock_gate gate (.pal_clk,.ntsc_clk (half_clk),.reset (! reset_n),.clock_enable,.select_ntsc,
    .pixel_clk);
    reg previous_select = 0;
    integer off_cycles = 0;

    always @ (posedge clk) if (reset_n) begin
        if (! clock_enable) off_cycles <= off_cycles + 1;
        else off_cycles <= 0;
        if (select_ntsc != previous_select && off_cycles < 16) $fatal (1, "switch before gates drain");
        previous_select <= select_ntsc;
        if (ready && (active_flags [4] != select_ntsc || ! clock_enable)) $fatal (1, "ready with wrong clock");
    end

    always @ (posedge pal_clk or posedge half_clk) if (gate.pal_enable [1] && gate.ntsc_enable [1]) $fatal (1,
    "clock gates overlap");
    realtime last_edge = 0, period;
    integer edges = 0;

    always @ (posedge pixel_clk) if (ready) begin
        if (edges > 2) begin
            period = $realtime - last_edge;
            if (select_ntsc ? (period < 12.79 || period > 12.81): (period < 6.39 || period > 6.41)) $fatal (1,
            "wrong pixel period %f", period);
        end
        edges = edges + 1;
        last_edge = $realtime;
    end else edges = 0;

    task settle;
        begin
            wait (! ready);
            wait (ready);
            repeat (20) @ (negedge clk);
        end
    endtask
    initial begin
        repeat (3) @ (negedge clk);
        reset_n = 1;
        settle ();
        for (integer i = 0; i < 8; i = i + 1) begin
            mode_flags = { ~ mode_flags [4], 4 ' (i) };
            settle ();
        end
        $display ("OUTPUT CLOCK PASSED: 8 switches, no overlapping gates, correct 2:1 clocks");
        $finish;
    end
    initial begin
        # 50000;
        $fatal (1, "clock timeout");
    end
endmodule

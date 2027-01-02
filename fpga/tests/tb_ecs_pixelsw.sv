// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_ecs_pixelsw # (parameter integer HS_SKEW = 0, PAL = 0, RECOVER = 0);
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0, hs_in = 1, vs_in = 1, cdac = 0;
    localparam real HALF = PAL ? 70.484: 69.842;
    localparam integer LINE_PIXELS = PAL ? 1816: 1820;
    reg clock_run = 1;

    always # (HALF) if (clock_run) cdac = ~ cdac;
    reg [11: 0] rgb_in = 0;
    integer px = 0;
    initial begin
        forever begin
            # (HALF / 2);
            px = (px + 1) % LINE_PIXELS;
            rgb_in <= # 10 px;
        end
    end
    initial begin
        # (HALF - 25 + HS_SKEW);
        forever begin
            hs_in = 0;
            # 4700;
            hs_in = 1;
            # (HALF * (LINE_PIXELS / 2) - 4700);
        end
    end
    wire transparent;
    wire ce, blank, hs, vs, fs, cg, fp;
    wire [23: 0] rgb;
    wire [31: 0] phase;
    legacy_picture_inputs dut (.clk,.reset_n,.rgb_in,.pixelsw_in (rgb_in [0]),.transparent (transparent),
    .hs_in,.vs_in,.cdac_in (cdac),.pal_in (PAL != 0),.field_pal (fp),.sample_ce (ce),.rgb,.blank,.hs,
    .vs,.frame_start (fs),.clock_good (cg),.phase_status (phase));
    reg was_blank = 1;
    integer starts = 0, minpx = 4095, maxpx = 0, p, width = 0, good_rows = 0;
    reg checking = 1;
    integer before_recovery = 0;

    always @ (negedge clk) if (ce && cg) begin
        if (transparent !== rgb [4]) $fatal (1, "PIXELSW is not aligned to selected RGB bank");
        if (checking && ! blank && was_blank) begin
            p = { rgb [23: 20], rgb [15: 12], rgb [7: 4] };
            if (p < minpx) minpx = p;
            if (p > maxpx) maxpx = p;
            starts = starts + 1;
        end
        if (checking && ! blank) begin
            if ({ rgb [23: 20], rgb [15: 12], rgb [7: 4] } != 276 + width) $fatal (1, "pixel sequence at %0d got %h",
            width, rgb);
            width = width + 1;
        end
        if (checking && blank && ! was_blank) begin
            if (width != 1472) $fatal (1, "row width %0d", width);
            good_rows = good_rows + 1;
            width = 0;
        end
        was_blank = blank;
    end
    initial begin
        # 7 reset_n = 1;
        # 2000000;
        if (RECOVER) begin
            checking = 0;
            before_recovery = starts;
            clock_run = 0;
            # 2000;
            if (cg) $fatal (1, "clock loss not detected");
            clock_run = 1;
            # 10000;
            if (! cg) $fatal (1, "clock did not recover");
            // Reacquire on a complete row following the interrupted row.
            @ (negedge hs_in);
            # 1000;
            width = 0;
            was_blank = 1;
            checking = 1;
        end
        # 2000000;
        $display ("ORIGIN HS_SKEW=%0d rows=%0d first_pixel_min=%0d max=%0d delta=%0d", HS_SKEW, starts, minpx,
        maxpx, maxpx - minpx);
        if (starts < 40 || good_rows < 40) $fatal (1, "insufficient active rows");
        if (minpx != 276 || maxpx != 276) $fatal (1, "source pixel origin moved: %0d..%0d", minpx, maxpx);
        if (RECOVER && starts <= before_recovery + 10) $fatal (1, "no recovered rows");
        $display ("ECS PIXELSW PASS PAL=%0d SKEW=%0d RECOVER=%0d width=1472", PAL, HS_SKEW, RECOVER);
        $finish;
    end
endmodule

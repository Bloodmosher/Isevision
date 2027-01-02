// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps
// Independent asynchronous 35 ns pixel stream. Free-running clocks walk
// through all observer phases; RGB bits settle independently after each pixel.

module tb_sampling_margin # (parameter SKEW = 0);
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0, cdac_in = 0, pixel = 0;
    reg [11: 0] rgb_in = 0;
    wire sample_ce, blank, hs, vs, frame_start, clock_good;
    wire [23: 0] rgb;
    wire [31: 0] phase_status;

    always # 69.8415 cdac_in = ~ cdac_in;

    always # 34.92075 pixel = ~ pixel;

    always @ (pixel) begin
        # (5 + SKEW) rgb_in [11: 8] = pixel ? 4'hf: 0;
        # 3 rgb_in [7: 4] = pixel ? 4'ha: 4'h5;
        # 3 rgb_in [3: 0] = pixel ? 4'h5: 4'ha;
    end
    legacy_picture_inputs dut (.pal_in (1'b0),.field_pal (),.clk,.reset_n,.rgb_in,.pixelsw_in (1'b0),
    .hs_in (1'b1),.vs_in (1'b1),.cdac_in,
    .sample_ce,.blank,.hs,.vs,.frame_start,.clock_good,.rgb,.phase_status);
    integer cycles = 0, last_cycle = 0, samples = 0;
    reg [23: 0] previous;

    always @ (negedge clk) begin
        cycles = cycles + 1;
        if (clock_good && sample_ce && cycles > 100) begin
            if (rgb !== 24'hffaa55 && rgb !== 24'h0055aa) $fatal (1, "mixed RGB skew=%0d rgb=%h", SKEW, rgb);
            if (samples > 0) begin
                if (rgb === previous) $fatal (1, "missing distinct pixel");
                if (cycles - last_cycle < 3 || cycles - last_cycle > 4) $fatal (1, "cadence %0d", cycles - last_cycle);
            end
            samples = samples + 1;
            previous = rgb;
            last_cycle = cycles;
        end
    end
    initial begin
        # 103 reset_n = 1;
        # 1000000;
        if (samples < 28000) $fatal (1, "missing samples %0d", samples);
        $display ("MARGIN PASS: skew=%0d ns, %0d distinct pixels across asynchronous clock phases", SKEW,
        samples);
        $finish;
    end
endmodule

// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_mode_copies;
    localparam MULTI_OUTPUT = 1;
    reg pixel_clk = 0;

    always # 5 pixel_clk = ~ pixel_clk;
    reg pixel_reset_n = 0;
    reg [4: 0] flags_pix_meta = 0, flags_pix = 0;

    always @ (posedge pixel_clk or negedge pixel_reset_n) if (! pixel_reset_n) flags_pix <= 4;
    else flags_pix <= flags_pix_meta;
    // Same second-stage latency as flags_pix, but dedicated physical drivers.
    (* preserve, altera_attribute = "-name DONT_MERGE_REGISTER ON" *) reg output_mode_scaler, output_mode_refresh;

    always @ (posedge pixel_clk or negedge pixel_reset_n)
    if (! pixel_reset_n) begin
        output_mode_scaler <= 0;
        output_mode_refresh <= 0;
    end
    else begin
        output_mode_scaler <= flags_pix_meta [4];
        output_mode_refresh <= flags_pix_meta [4];
    end
    wire scaler_720 = MULTI_OUTPUT && output_mode_scaler;
    wire refresh_720 = MULTI_OUTPUT && output_mode_refresh;

    integer i;
    initial begin
        # 2;
        pixel_reset_n = 1;
        # 1;
        pixel_reset_n = 0;
        # 10;
        if (scaler_720 !== 0 || refresh_720 !== 0) $fatal (1, "reset");
        pixel_reset_n = 1;
        for (i = 0; i < 500; i = i + 1) begin
            @ (negedge pixel_clk);
            flags_pix_meta = $random;
            @ (posedge pixel_clk);
            # 1;
            if (scaler_720 !== flags_pix [4] || refresh_720 !== flags_pix [4]) $fatal (1, "mode latency mismatch");
        end
        $display ("MODE COPIES PASS: reset and 500 mode transitions match original latency");
        $finish;
    end
endmodule

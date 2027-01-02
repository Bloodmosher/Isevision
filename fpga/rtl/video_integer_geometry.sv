// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Source-to-output geometry
//
// Calculate the centered active rectangle and source-coordinate mapping used by integer scaling
// and filtered scanout. Geometry updates are scheduled across clock cycles; the top and bottom
// calculations have different timing requirements documented in the SDC. Do not turn the
// multicycle bottom path into an unconstrained path.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Blanking-time geometry calculator; repeated addition avoids live dividers.
// AUTO and SUPER preserve every C280 sample; manual LORES/HIRES select one
// sample per four/two. Full captured borders are retained, not nominal crops.

module video_integer_geometry # (parameter integer H_ACTIVE = 1920, V_ACTIVE = 1080, MULTI_OUTPUT = 0) (
    input wire output_720,
    input wire clk, reset_n, start, input wire [11: 0] width, input wire [10: 0] height,
    input wire [1: 0] pixel_width,
    output reg [1: 0] shift, output reg [3: 0] xscale, yscale,
    output reg [11: 0] left, right, top, bottom, output reg ready
    );
    wire [11: 0] h_active = (MULTI_OUTPUT && output_720) ? 12'd1280: H_ACTIVE;
    wire [11: 0] v_active = (MULTI_OUTPUT && output_720) ? 12'd720: V_ACTIVE;
    reg [3: 0] state, k, xf, yf;
    reg [11: 0] w, h;
    reg [15: 0] wx, hy;
    reg [15: 0] outw, outh;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= 0;
            k <= 0;
            xf <= 1;
            yf <= 1;
            w <= 0;
            h <= 0;
            wx <= 0;
            hy <= 0;
            outw <= 0;
            outh <= 0;
            shift <= 0;
            xscale <= 1;
            yscale <= 1;
            left <= 0;
            right <= 0;
            top <= 0;
            bottom <= 0;
            ready <= 0;
        end
        else if (start) begin
            shift <= pixel_width == 1 ? 2: pixel_width == 2 ? 1: 0;
            w <= pixel_width == 1 ? ({ 1'b0, width } + 13'd3) >> 2: pixel_width == 2 ? ({ 1'b0, width } + 13'd1) >> 1: width;
            h <= height;
            xf <= 1;
            yf <= 1;
            k <= 1;
            wx <= 0;
            hy <= 0;
            ready <= 0;
            state <= 1;
        end else case (state)
            1: begin
                wx <= wx + w;
                hy <= hy + h;
                state <= 2;
            end
            2: begin
                if (wx <= h_active) xf <= k;
                if (hy <= v_active) yf <= k;
                if (k == 8) state <= 3;
                else begin
                    k <= k + 1'b1;
                    state <= 1;
                end
            end
            // Limit horizontal enlargement to vertical enlargement for square-pixel
            // manual profiles; never shrink or interpolate an integer-mode pixel.
            3: begin
                xscale <= xf < yf ? xf: yf;
                yscale <= yf;
                state <= 4;
            end
            4: begin
                outw <= w * xscale;
                outh <= h * yscale;
                state <= 5;
            end
            5: begin
                left <= outw <= h_active ? (h_active - outw) >> 1: 0;

                top <= outh <= v_active ? (v_active - outh) >> 1: 0;

                state <= 6;
            end
            6: begin
                right <= outw <= h_active ? left + outw: h_active;
                bottom <= outh <= v_active ? top + outh: v_active;
                ready <= w > 0 && h > 0 && w <= h_active && h <= v_active;
                state <= 0;
            end
            default: state <= 0;
        endcase
    end
endmodule

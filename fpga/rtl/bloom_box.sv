// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Spatial bloom filtering
//
// Accumulate a local neighborhood to spread bright pixels into a glow. Line history and
// arithmetic width are part of the filter definition. Preserve pipeline delay so the glow is
// combined with the matching source pixel.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

`default_nettype none
// Centered zero-extended box stage. Coordinates include padding and may be
// negative at downstream stages. Every register/RAM port obeys ce.
// H and V latency: 6 accepted clocks.

module bloom_box # (
    parameter integer R = 9, VERTICAL = 0, MAX_W = 384
    ) (input wire clk, rst, ce, input wire [9: 0] width, height,
    input wire signed [11: 0] x, y, input wire [38: 0] pixel,
    output reg signed [11: 0] ox, oy, output reg [38: 0] result);
    localparam integer K = 2 * R + 1, RECIP = (524288 + K - 1) / K;
    wire gate = VERTICAL ? (x >= 0 && x < $signed ({ 2'b0, width }) && y >= 0 && y < $signed ({ 2'b0, height }) + R)
    : (y >= 0 && y < $signed ({ 2'b0, height }) && x >= 0 && x < $signed ({ 2'b0, width }) + R);
    wire real_sample = VERTICAL ? y < $signed ({ 2'b0, height }): x < $signed ({ 2'b0, width });
    wire first = VERTICAL ? y == 0: x == 0;
    wire old_valid = VERTICAL ? y >= K: x >= K;
    wire [38: 0] incoming = real_sample ? pixel: 39'd0;
    wire [53: 0] sum_value;
    wire signed [11: 0] norm_x, norm_y;
    wire norm_valid;
    genvar c;
    generate if (VERTICAL) begin: vertical
            localparam integer DEPTH = K * MAX_W + 8, AW = $clog2 (DEPTH);
            (* ramstyle = "M10K" *) reg [38: 0] history [0: DEPTH - 1];
            (* ramstyle = "M10K" *) reg [53: 0] sums [0: MAX_W - 1];
            reg [AW - 1: 0] wp, wp_q;
            reg [AW: 0] distance;
            // Width is constant for the frame. Prime before old history becomes valid.

            always @ (posedge clk) if (rst || ce) distance <= K * width;
            wire [AW: 0] read_wide = { 1'b0, wp } >= distance ? { 1'b0, wp } - distance: { 1'b0, wp } + DEPTH - distance;
            reg [38: 0] old_q, in_q;
            reg [53: 0] sum_q;
            reg gate_q, first_q, old_valid_q;
            reg signed [11: 0] xq, yq;
            wire [53: 0] next_sum;
            for (c = 0; c < 3; c = c + 1) begin: channel
                assign next_sum [c * 18 +: 18] = (first_q ? 18'd0: sum_q [c * 18 +: 18]) -
                (old_valid_q ? { 5'd0, old_q [c * 13 +: 13] }: 18'd0) + { 5'd0, in_q [c * 13 +: 13] };
            end
            // Extra ring entries make read and delayed-write addresses distinct, even
            // at maximum width. Column writes retire before revisit (width >= 16).

            always @ (posedge clk) if (ce) begin
                if (gate) begin
                    old_q <= history [read_wide [AW - 1: 0]];
                    sum_q <= sums [x];
                end
                if (gate_q && ! rst) begin
                    history [wp_q] <= in_q;
                    sums [xq] <= next_sum;
                end
            end

            always @ (posedge clk) begin
                if (rst) begin
                    wp <= 0;
                    wp_q <= 0;
                    gate_q <= 0;
                    first_q <= 0;
                    old_valid_q <= 0;
                    xq <= - 1024;
                    yq <= - 1024;
                    in_q <= 0;
                end
                else if (ce) begin
                    gate_q <= gate;
                    first_q <= first;
                    old_valid_q <= old_valid;
                    xq <= x;
                    yq <= y;
                    wp_q <= wp;
                    in_q <= incoming;
                    if (gate) wp <= wp == DEPTH - 1 ? 0: wp + 1'b1;
                end
            end
            assign sum_value = next_sum;
            assign norm_x = xq;
            assign norm_y = yq - R;
            assign norm_valid = gate_q && yq >= R;
        end else begin: horizontal
            reg [38: 0] history [0: K - 1];
            reg [53: 0] running;
            reg gate_q, first_q, old_valid_q;
            reg [38: 0] incoming_q;
            reg signed [11: 0] xq, yq;
            // Register edge/zero-padding decisions before the running-sum carry chains.
            // This also gives width/coordinate comparisons their own timing stage.

            always @ (posedge clk) begin
                if (rst) begin
                    gate_q <= 0;
                    first_q <= 0;
                    old_valid_q <= 0;
                    incoming_q <= 0;
                    xq <= - 1024;
                    yq <= - 1024;
                end
                else if (ce) begin
                    gate_q <= gate;
                    first_q <= first;
                    old_valid_q <= old_valid;
                    incoming_q <= incoming;
                    xq <= x;
                    yq <= y;
                end
            end
            wire [53: 0] next_sum;
            for (c = 0; c < 3; c = c + 1) begin: channel
                assign next_sum [c * 18 +: 18] = (first_q ? 18'd0: running [c * 18 +: 18]) -
                (old_valid_q ? { 5'd0, history [K - 1] [c * 13 +: 13] }: 18'd0) + { 5'd0, incoming_q [c * 13 +: 13] };
            end

            always @ (posedge clk) begin
                if (rst) running <= 0;
                else if (ce && gate_q) begin
                    running <= next_sum;
                    history [0] <= incoming_q;
                    for (integer i = 1; i < K; i = i + 1) history [i] <= history [i - 1];
                end
            end
            assign sum_value = next_sum;
            assign norm_x = xq - R;
            assign norm_y = yq;
            assign norm_valid = gate_q && xq >= R;
        end
    endgenerate
    reg [53: 0] sum0;
    reg [18: 0] numerator [0: 2], numerator_q [0: 2], numerator_3 [0: 2];
    reg [36: 0] product [0: 2];
    reg [23: 0] back3 [0: 2];
    reg [17: 0] quotient3 [0: 2];
    reg signed [11: 0] x0, y0, x1, y1, x2, y2, x3, y3;
    reg v0, v1, v2, v3;
    wire [17: 0] q0 [0: 2];

    always @ (posedge clk) if (ce) sum0 <= sum_value;
    generate for (c = 0; c < 3; c = c + 1) begin: divide
            assign q0 [c] = product [c] >> 19;

            always @ (posedge clk) if (ce) begin
                numerator [c] <= { 1'b0, sum0 [c * 18 +: 18] } + K / 2;
                numerator_q [c] <= numerator [c];
                product [c] <= numerator [c] * RECIP;
                quotient3 [c] <= q0 [c];
                back3 [c] <= q0 [c] * K;
                numerator_3 [c] <= numerator_q [c];
                result [c * 13 +: 13] <= v3 ? (back3 [c] > numerator_3 [c] ? quotient3 [c] - 1'b1: quotient3 [c]): 13'd0;
            end
        end
    endgenerate

    always @ (posedge clk) begin
        if (rst) begin
            x0 <= - 1024;
            y0 <= - 1024;
            x1 <= - 1024;
            y1 <= - 1024;
            x2 <= - 1024;
            y2 <= - 1024;
            x3 <= - 1024;
            y3 <= - 1024;
            ox <= - 1024;
            oy <= - 1024;
            v0 <= 0;
            v1 <= 0;
            v2 <= 0;
            v3 <= 0;
        end
        else if (ce) begin
            x0 <= norm_x;
            y0 <= norm_y;
            x1 <= x0;
            y1 <= y0;
            x2 <= x1;
            y2 <= y1;
            x3 <= x2;
            y3 <= y2;
            ox <= x3;
            oy <= y3;
            v0 <= norm_valid;
            v1 <= v0;
            v2 <= v1;
            v3 <= v2;
        end
    end
endmodule
`default_nettype wire

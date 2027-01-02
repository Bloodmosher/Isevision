// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Resource-conscious bloom pipeline
//
// Separate bright-pixel extraction, row storage and final composition. The lighter
// implementation shares the established control settings while reducing hardware cost. Preserve
// alignment through every helper stage and clamp additions instead of allowing color wraparound.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

`default_nettype none

module bloom_glow # (parameter GAIN = 125) (input wire clk, rst, ce, valid, input wire signed [11: 0] x,
    y,
    input wire [38: 0] near_rgb, far_rgb, output wire [47: 0] glow, output wire valid_out, output wire [9: 0] x_out,
    y_out);
    reg [20: 0] weighted [0: 2];
    reg [28: 0] num2 [0: 2], num3 [0: 2], num4 [0: 2];
    reg [44: 0] prod3 [0: 2];
    reg [15: 0] glow5 [0: 2], q4 [0: 2];
    reg [31: 0] back4 [0: 2];
    reg [38: 0] near0, far0;
    reg [5: 0] vp;
    reg [9: 0] xp [0: 5], yp [0: 5];
    assign valid_out = vp [5];
    assign x_out = xp [5];
    assign y_out = yp [5];

    always @ (posedge clk) begin
        if (rst) vp <= 0;
        else if (ce) vp <= { vp [4: 0], valid };
        if (ce) begin
            near0 <= near_rgb;
            far0 <= far_rgb;
            xp [0] <= x;
            yp [0] <= y;
            for (integer i = 1; i < 6; i = i + 1) begin
                xp [i] <= xp [i - 1];
                yp [i] <= yp [i - 1];
            end
        end
    end
    genvar c;
    generate for (c = 0; c < 3; c = c + 1) begin: channel
            wire [15: 0] q0 = prod3 [c] >> 29;
            assign glow [c * 16 +: 16] = glow5 [c];

            always @ (posedge clk) if (ce) begin
                weighted [c] <= near0 [c * 13 +: 13] * 21'd92 + far0 [c * 13 +: 13] * 21'd118;
                num2 [c] <= weighted [c] * GAIN + 29'd5000;
                prod3 [c] <= num2 [c] * 16'd53688;
                num3 [c] <= num2 [c];
                q4 [c] <= q0;
                back4 [c] <= q0 * 16'd10000;
                num4 [c] <= num3 [c];
                glow5 [c] <= back4 [c] > num4 [c] ? q4 [c] - 1'b1: q4 [c];
            end
        end
    endgenerate
endmodule

// Exact reference soft limiter, ten clocks; no framebuffer or pixel-clock changes.

module bloom_limit (input wire clk, rst, valid, input wire [23: 0] base, input wire [47: 0] glow,
    output reg [23: 0] rgb, output wire valid_out);
    reg [9: 0] vp;
    reg [23: 0] p [0: 8];
    reg [15: 0] denom [0: 7] [0: 2];
    reg [23: 0] remn [0: 8] [0: 2];
    reg [7: 0] quotient [0: 8] [0: 2];
    assign valid_out = vp [9];

    always @ (posedge clk) begin
        if (rst) vp <= 0;
        else vp <= { vp [8: 0], valid };
        p [0] <= base;
        for (integer i = 1; i < 9; i = i + 1) p [i] <= p [i - 1];
    end
    genvar c, s;
    generate for (c = 0; c < 3; c = c + 1) begin: channel
            wire [15: 0] d = 16'd2040 + glow [c * 16 +: 16];

            always @ (posedge clk) begin
                denom [0] [c] <= d;
                remn [0] [c] <= (8'd255 - base [c * 8 +: 8]) * glow [c * 16 +: 16] + (d >> 1);
                quotient [0] [c] <= 0;
                rgb [c * 8 +: 8] <= p [8] [c * 8 +: 8] + quotient [8] [c];
            end
            for (s = 0; s < 8; s = s + 1) begin: divide
                wire [23: 0] trial = { 8'd0, denom [s] [c] } << (7 - s);

                always @ (posedge clk) begin
                    remn [s + 1] [c] <= remn [s] [c] >= trial ? remn [s] [c] - trial: remn [s] [c];
                    quotient [s + 1] [c] <= quotient [s] [c] | (remn [s] [c] >= trial ? (8'd1 << (7 - s)): 8'd0);
                end
                if (s < 7)

                always @ (posedge clk) denom [s + 1] [c] <= denom [s] [c];
            end
        end
    endgenerate
endmodule

module bloom_light_core # (parameter MAX_W = 384) (input wire clk, rst, ce, input wire [9: 0] width,
    height,
    input wire signed [11: 0] x, y, input wire [38: 0] emission, output wire [47: 0] glow,
    output wire valid_out, output wire [9: 0] x_out, y_out);
    wire [38: 0] stage [0: 1] [0: 4];
    wire signed [11: 0] sx [0: 1] [0: 4], sy [0: 1] [0: 4];
    genvar b, s;
    generate for (b = 0; b < 2; b = b + 1) begin: branch
            assign stage [b] [0] = emission;
            assign sx [b] [0] = x;
            assign sy [b] [0] = y;
            for (s = 0; s < 4; s = s + 1) begin: box
                bloom_box # (.R (b == 0 ? 2: 9),.VERTICAL (s % 2),.MAX_W (MAX_W)) box_i (.clk,.rst,.ce,.width,.height,
                .x (sx [b] [s]),.y (sy [b] [s]),.pixel (stage [b] [s]),.ox (sx [b] [s + 1]),.oy (sy [b] [s + 1]),
                .result (stage [b] [s + 1]));
            end
        end
    endgenerate
    wire [13: 0] line_slots = { 4'd0, width } + 14'd82;
    reg [13: 0] near_delay;

    always @ (posedge clk) if (rst || ce) near_delay <= 14 * line_slots + 14;
    wire [38: 0] aligned_near;
    bloom_slot_delay # (.BITS (39),.DEPTH (14 * (MAX_W + 82) + 32)) near_align (.clk,.rst,.ce,.stages (near_delay),
    .din (stage [0] [4]),.dout (aligned_near));
    wire active = sx [1] [4] >= 0 && sx [1] [4] < $signed ({ 2'd0, width }) && sy [1] [4] >= 0 && sy [1] [4] < $signed ({ 2'd0,
    height });
    bloom_glow mix_i (.clk,.rst,.ce,.valid (active),.x (sx [1] [4]),.y (sy [1] [4]),.near_rgb (aligned_near),
    .far_rgb (stage [1] [4]),.glow,.valid_out,.x_out,.y_out);
endmodule

module bloom_light_rows # (parameter ADJUSTABLE = 0, MAX_W = 384) (
    input wire clk, reset_n, start, enable, input wire [1: 0] strength, threshold_select, input wire [9: 0] width,
    height,
    input wire row_consumed, input wire [9: 0] consumed_row,
    output wire fetch_request, output wire [9: 0] fetch_row, input wire fetch_accept,
    input wire fetch_valid, input wire [8: 0] fetch_column, input wire [127: 0] fetch_rgb,
    input wire fetch_done, fetch_error, input wire [9: 0] query_row, output wire row_ready, output reg active,
    input wire [10: 0] cache_address, output reg [47: 0] cache_glow, cache_next);
    (* ramstyle = "M10K" *) reg [95: 0] input_row [0: MAX_W - 1];
    (* ramstyle = "M10K" *) reg [47: 0] cache_a [0: 2047], cache_b [0: 2047];
    reg [3: 0] valid_rows;
    reg [9: 0] tags [0: 3];
    reg [9: 0] w, h, fx, fy, consumed;
    reg [1: 0] lane;
    reg loaded, inflight;
    reg signed [11: 0] xq, yq;
    reg [95: 0] input_q;
    reg [1: 0] lane_q;
    reg inside_q;
    wire allowed = active && fy < h + 20 && fy <= consumed + 20;
    assign fetch_request = allowed && fy < h && ! loaded && ! inflight;
    assign fetch_row = fy;
    wire step = allowed && (fy >= h || loaded), core_reset = ! reset_n || start;
    wire [38: 0] emission;
    wire signed [11: 0] ex, ey;
    // Separate RAM/lane selection from the peak/threshold path at 100 MHz.
    (* altera_attribute = "-name AUTO_PACKED_REGISTERS_STRATIXII OFF" *) reg [23: 0] selected_rgb;
    reg signed [11: 0] selected_x, selected_y;

    always @ (posedge clk) begin
        selected_rgb <= inside_q ? input_q [lane_q * 24 +: 24]: 24'd0;
        if (core_reset) begin
            selected_x <= - 1024;
            selected_y <= - 1024;
        end
        else begin
            selected_x <= xq;
            selected_y <= yq;
        end
    end
    bloom_emit # (.ADJUSTABLE (ADJUSTABLE)) emit_i (.threshold_select,.clk,.rst (core_reset),.ce (1'b1),
    .rgb (selected_rgb),.x (selected_x),.y (selected_y),.emission,.ox (ex),.oy (ey));
    reg [14: 0] sum [0: 2];
    reg [38: 0] average;
    reg avg_valid;
    reg signed [11: 0] ax, ay;

    always @ (posedge clk) begin
        if (core_reset) begin
            avg_valid <= 0;
            for (integer c = 0; c < 3; c = c + 1) sum [c] <= 0;
        end
        else begin
            avg_valid <= ex >= 0 && ey >= 0 && ex [1: 0] == 3;
            if (ex >= 0 && ey >= 0) begin
                for (integer c = 0; c < 3; c = c + 1) begin
                    if (ex [1: 0] == 0) sum [c] <= emission [c * 13 +: 13];
                    else sum [c] <= sum [c] + emission [c * 13 +: 13];
                    if (ex [1: 0] == 3) average [c * 13 +: 13] <= (sum [c] + { 2'd0, emission [c * 13 +: 13] } + 15'd2) >> 2;
                end
                ax <= ex >>> 2;
                ay <= ey;
            end
        end
    end
    wire [47: 0] result;
    wire [47: 0] scaled_result;
    wire result_valid;
    genvar sc;
    generate for (sc = 0; sc < 3; sc = sc + 1) begin: strength_scale
            wire [15: 0] value = result [sc * 16 +: 16];
            wire [16: 0] scaled = ! ADJUSTABLE ? { 1'b0, value }: strength == 0 ? { 2'b0, value [15: 1] }: strength == 1 ? { 1'b0, value }: strength == 2 ? ({ 1'b0,
            value } + { 2'b0, value [15: 1] }): { value, 1'b0 };
            assign scaled_result [sc * 16 +: 16] = scaled [16] ? 16'hffff: scaled [15: 0];
        end
    endgenerate
    wire [9: 0] result_x, result_y;
    bloom_light_core # (.MAX_W (MAX_W)) core (.clk,.rst (core_reset),.ce (avg_valid),.width (w),.height (h),
    .x (ax),.y (ay),.emission (average),.glow (result),.valid_out (result_valid),.x_out (result_x),.y_out (result_y));
    assign row_ready = active && valid_rows [query_row [1: 0]] && tags [query_row [1: 0]] == query_row;
    wire [10: 0] next_address = { cache_address [10: 9], cache_address [8: 0] == w - 1 ? cache_address [8: 0]: cache_address [8: 0] + 9'd1 };

    always @ (posedge clk) begin
        if (fetch_valid) input_row [fetch_column] <= { fetch_rgb [119: 96], fetch_rgb [87: 64], fetch_rgb [55: 32], fetch_rgb [23: 0] };
        if (step && fx < w && fy < h) input_q <= input_row [fx];
        if (avg_valid && result_valid) begin
            cache_a [{ result_y [1: 0], result_x [8: 0] }] <= scaled_result;
            cache_b [{ result_y [1: 0], result_x [8: 0] }] <= scaled_result;
        end
        cache_glow <= cache_a [cache_address];
        cache_next <= cache_b [next_address];
    end

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            active <= 0;
            valid_rows <= 0;
            w <= 0;
            h <= 0;
            fx <= 0;
            fy <= 0;
            lane <= 0;
            consumed <= 0;
            loaded <= 0;
            inflight <= 0;
            xq <= - 1024;
            yq <= - 1024;
            inside_q <= 0;
            lane_q <= 0;
        end
        else if (start) begin
            active <= enable;
            valid_rows <= 0;
            w <= width;
            h <= height;
            fx <= 0;
            fy <= 0;
            lane <= 0;
            consumed <= 0;
            loaded <= 0;
            inflight <= 0;
            xq <= - 1024;
            yq <= - 1024;
            inside_q <= 0;
        end
        else begin
            xq <= step ? $signed ({ 1'b0, fx [8: 0], lane }): - 12'sd1024;
            yq <= step ? $signed ({ 2'b0, fy }): - 12'sd1024;
            inside_q <= step && fx < w && fy < h;
            lane_q <= lane;
            if (step) begin
                lane <= lane + 1'b1;
                if (lane == 3) begin
                    if (fx == w + 81) begin
                        fx <= 0;
                        fy <= fy + 1'b1;
                        loaded <= 0;
                    end else fx <= fx + 1'b1;
                end
            end
            if (fetch_accept) inflight <= 1;
            if (fetch_done) begin
                inflight <= 0;
                loaded <= ! fetch_error;
                if (fetch_error) active <= 0;
            end
            if (row_consumed) consumed <= consumed_row;
            if (avg_valid && result_valid && result_x == w - 1) begin
                valid_rows [result_y [1: 0]] <= 1;
                tags [result_y [1: 0]] <= result_y;
            end
        end
    end
endmodule
// Two source samples per memory clock keep row completion within scanout budget.

module bloom_light_compose # (parameter DIAGNOSTIC = 0) (input wire buffer_test, input wire clk,
    reset_n, start, input wire streaming, input wire [11: 0] width, input wire bank,
    input wire native_write, input wire [9: 0] native_address, input wire [127: 0] native_data,
    output wire [8: 0] glow_column, input wire [47: 0] glow_current, glow_next,
    output reg write_enable, output reg [9: 0] write_address, output reg [95: 0] write_data, output reg done);
    (* ramstyle = "M10K" *) reg [95: 0] native_rows [0: 1023];
    reg [95: 0] native_q;
    reg running;
    reg [9: 0] available_words;
    wire advance = running && { 1'b0, pair_index [9: 1] } < available_words;
    reg [9: 0] pair_index, pair_q;
    reg bank_q, v1, v2;
    reg [9: 0] tag2;
    reg [9: 0] tags [0: 9];
    reg [23: 0] base0, base1;
    reg [47: 0] g0, g1, low_half;
    wire [23: 0] rgb0, rgb1;
    wire out_valid;
    assign glow_column = pair_index [9: 1];

    function automatic [15: 0] interp (input [15: 0] a, b, input [1: 0] lane);
        reg [17: 0] total;
        begin
            case (lane)
                0: total = { a, 2'b00 };
                1: total = ({ 2'b0, a } << 1) + a + b;
                2: total = ({ 2'b0, a } + b) << 1;
                3: total = a + ({ 2'b0, b } << 1) + b;
            endcase
            interp = (total + 18'd2) >> 2;
        end
    endfunction
    bloom_limit limit0 (.clk,.rst (! reset_n || start),.valid (v2),.base (base0),.glow ((DIAGNOSTIC && buffer_test) ? 48'd0: g0),
    .rgb (rgb0),.valid_out (out_valid));
    bloom_limit limit1 (.clk,.rst (! reset_n || start),.valid (v2),.base (base1),.glow ((DIAGNOSTIC && buffer_test) ? 48'd0: g1),
    .rgb (rgb1),.valid_out ());

    always @ (posedge clk) begin
        if (native_write) native_rows [native_address] <= { native_data [119: 96], native_data [87: 64], native_data [55: 32], native_data [23: 0] };
        native_q <= native_rows [{ bank, pair_index [9: 1] }];
        pair_q <= pair_index;
        bank_q <= bank;
        tag2 <= pair_q;
        tags [0] <= tag2;
        for (integer i = 1; i < 10; i = i + 1) tags [i] <= tags [i - 1];
        base0 <= pair_q [0] ? native_q [71: 48]: native_q [23: 0];
        base1 <= pair_q [0] ? native_q [95: 72]: native_q [47: 24];
        for (integer c = 0; c < 3; c = c + 1) begin
            g0 [c * 16 +: 16] <= interp (glow_current [c * 16 +: 16], glow_next [c * 16 +: 16], { pair_q [0],
            1'b0 });
            g1 [c * 16 +: 16] <= interp (glow_current [c * 16 +: 16], glow_next [c * 16 +: 16], { pair_q [0],
            1'b1 });
        end
    end

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            running <= 0;
            available_words <= 0;
            pair_index <= 0;
            v1 <= 0;
            v2 <= 0;
            write_enable <= 0;
            write_address <= 0;
            write_data <= 0;
            done <= 0;
            low_half <= 0;
        end
        else begin
            v1 <= advance;
            v2 <= v1;
            write_enable <= 0;
            done <= 0;
            if (start) begin
                running <= 1;
                pair_index <= 0;
                available_words <= streaming ? 0: (width >> 2);
                v1 <= 0;
                v2 <= 0;
            end
            else if (advance) begin
                if (pair_index == (width >> 1) - 1) running <= 0;
                else pair_index <= pair_index + 1'b1;
            end
            if (native_write && native_address [9] == bank) available_words <= { 1'b0, native_address [8: 0] } + 10'd1;
            if (out_valid) begin
                if (! tags [9] [0]) low_half <= { rgb1, rgb0 };
                else begin
                    write_enable <= 1;
                    write_address <= { bank, tags [9] [9: 1] };
                    write_data <= { rgb1, rgb0, low_half };
                    if (tags [9] == (width >> 1) - 1) done <= 1;
                end
            end
        end
    end
endmodule
`default_nettype wire

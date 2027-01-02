// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Bloom after composition
//
// Compute the glow from the composed image so foreground and framebuffer content share the
// effect. Control and pixel pipelines stay aligned through the line buffers. Saturation limits
// prevent an added glow from wrapping an eight-bit color channel.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Post-composition glow. Full-resolution base and UI are never quantized.
// A 16x16 highlight grid is captured, blurred during vertical blank, then
// bilinearly sampled over the next frame. No DDR access or cross-clock state.
// The previous complete frame supplies glow only; base latency is 30 clocks.

module isevision_fb_composed_bloom # (
    parameter WIDTH0 = 1920, HEIGHT0 = 1080, WIDTH1 = 1280, HEIGHT1 = 720
    ) (input wire clk, reset_n, frame_start, output_720, enable,
    input wire [1: 0] strength, threshold,
    input wire [23: 0] scene_rgb, ui_rgb, input wire ui_mask, de, hs, vs,
    output wire [23: 0] rgb, output wire out_de, out_hs, out_vs,
    output reg ready, output reg deadline_fault);
    localparam PITCH = 128, DEPTH = 16384, LATENCY = 30;
    (* ramstyle = "M10K" *) reg [11: 0] highlights [0: DEPTH - 1];
    (* ramstyle = "M10K" *) reg [11: 0] glow00 [0: DEPTH - 1], glow01 [0: DEPTH - 1], glow10 [0: DEPTH - 1], glow11 [0: DEPTH - 1];
    (* ramstyle = "M10K" *) reg [11: 0] column_peak [0: 127];
    reg [11: 0] column_q, emission_q;
    reg [23: 0] capture_rgb;
    reg [7: 0] capture_threshold;
    reg [11: 0] capture_x, capture_y;
    reg capture_de;

    always @ (posedge clk) begin
        capture_rgb <= scene_rgb;
        capture_threshold <= threshold_value;
        capture_x <= cx;
        capture_y <= cy;
    end

    always @ (posedge clk or negedge reset_n) if (! reset_n) capture_de <= 0;
    else capture_de <= de;
    reg [11: 0] row_peak_q, column_hold, tile_peak_q;
    reg first_row_q, end_q, last_row_q, image_end_q;
    reg write_peak, write_last, write_image_end;
    reg [6: 0] col_q, write_col;
    reg [13: 0] addr_q, write_addr;
    reg cap_de, cap_end, cap_last_row, cap_image_end, cap_first_col, cap_first_row;
    reg [6: 0] cap_col;
    reg [13: 0] cap_address;
    reg [11: 0] hpeak;
    reg [11: 0] px, py;
    reg old_de;
    reg active, mode;
    reg [1: 0] gain, cut;
    reg [11: 0] width, height;
    reg [7: 0] gw, gh;
    wire [11: 0] cx = frame_start ? 0: px, cy = frame_start ? 0: py;
    wire [1: 0] effective_cut = frame_start ? threshold: cut;
    wire [7: 0] threshold_value = effective_cut == 0 ? 108: effective_cut == 1 ? 140: effective_cut == 2 ? 172: 204;

    function automatic [11: 0] maximum (input [11: 0] a, b);
        for (integer c = 0; c < 3; c = c + 1) maximum [c * 4 +: 4] = a [c * 4 +: 4] > b [c * 4 +: 4] ? a [c * 4 +: 4]: b [c * 4 +: 4];
    endfunction
    reg [11: 0] emission;

    always @ * for (integer c = 0; c < 3; c = c + 1)
    emission [c * 4 +: 4] = capture_rgb [c * 8 +: 8] > capture_threshold ? (capture_rgb [c * 8 +: 8] - capture_threshold) >> 4: 0;
    wire [11: 0] row_peak = maximum (cap_first_col ? 12'd0: hpeak, emission_q);
    wire [11: 0] tile_peak = maximum (first_row_q ? 12'd0: column_hold, row_peak_q);
    wire image_end = write_image_end;

    always @ (posedge clk) begin
        column_q <= column_peak [capture_x [10: 4]];
        emission_q <= emission;
        cap_col <= capture_x [10: 4];
        cap_address <= { capture_y [10: 4], capture_x [10: 4] };
        cap_first_col <= capture_x [3: 0] == 0;
        cap_first_row <= capture_y [3: 0] == 0;
        cap_last_row <= capture_y [3: 0] == 15 || capture_y == height - 1;
        row_peak_q <= row_peak;
        column_hold <= column_q;
        first_row_q <= cap_first_row;
        col_q <= cap_col;
        addr_q <= cap_address;
        last_row_q <= cap_last_row;
        tile_peak_q <= tile_peak;
        write_col <= col_q;
        write_addr <= addr_q;
        write_last <= last_row_q;
    end

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            cap_de <= 0;
            cap_end <= 0;
            cap_image_end <= 0;
            end_q <= 0;
            image_end_q <= 0;
            write_peak <= 0;
            write_image_end <= 0;
        end
        else begin
            cap_de <= capture_de;
            cap_end <= capture_de && (capture_x [3: 0] == 15 || capture_x == width - 1);
            cap_image_end <= capture_de && capture_x == width - 1 && capture_y == height - 1;
            end_q <= cap_end;
            image_end_q <= cap_image_end;
            write_peak <= end_q;
            write_image_end <= image_end_q;
        end
    end
    // Stream nine taps per cell. Tags follow address, RAM, data, weight and
    // accumulator registers; pipeline drain completes before the next frame.
    reg running, feeding;
    reg [3: 0] tap;
    reg [7: 0] bx, by;
    reg signed [9: 0] sx, sy;

    always @ * begin
        sx = $signed ({ 2'd0, bx });
        sy = $signed ({ 2'd0, by });
        case (tap) 0, 3, 6: sx = $signed ({ 2'd0, bx }) - 10'sd1;
            2, 5, 8: sx = $signed ({ 2'd0, bx }) + 10'sd1;
            default: begin
            end
        endcase
        case (tap) 0, 1, 2: sy = $signed ({ 2'd0, by }) - 10'sd1;
            6, 7, 8: sy = $signed ({ 2'd0, by }) + 10'sd1;
            default: begin
            end
        endcase
    end
    reg [13: 0] sample_address;
    reg [11: 0] sample_q;
    (* altera_attribute = "-name AUTO_PACKED_REGISTERS_STRATIXII OFF" *) reg [11: 0] sample_hold;
    reg [3: 0] tap_tags [0: 3];
    reg [13: 0] address_tags [0: 4];
    reg [3: 0] valid_tags, inside_tags;
    reg [4: 0] last_tags;
    reg [5: 0] weighted [0: 2];
    reg [7: 0] sums [0: 2];
    reg sum_last, write_glow, write_final;
    reg [13: 0] finished_address, glow_address;
    reg [11: 0] blurred;

    always @ (posedge clk) begin
        if (write_peak && active) begin
            column_peak [write_col] <= tile_peak_q;
            if (write_last) highlights [write_addr] <= tile_peak_q;
        end
        sample_address <= { sy [6: 0], sx [6: 0] };
        sample_q <= highlights [sample_address];
        sample_hold <= sample_q;
        tap_tags [0] <= tap;
        address_tags [0] <= { by [6: 0], bx [6: 0] };
        for (integer i = 1; i < 4; i = i + 1) tap_tags [i] <= tap_tags [i - 1];
        for (integer i = 1; i < 5; i = i + 1) address_tags [i] <= address_tags [i - 1];
        for (integer c = 0; c < 3; c = c + 1) begin
            weighted [c] <= ! inside_tags [2] ? 6'd0: tap_tags [2] == 4 ? { sample_hold [c * 4 +: 4], 2'b00 }:
            (tap_tags [2] == 1 || tap_tags [2] == 3 || tap_tags [2] == 5 || tap_tags [2] == 7) ? { 1'b0, sample_hold [c * 4 +: 4], 1'b0 }: { 2'b0, sample_hold [c * 4 +: 4] };
            if (valid_tags [3]) sums [c] <= tap_tags [3] == 0 ? { 2'b0, weighted [c] }: sums [c] + { 2'b0, weighted [c] };
            blurred [c * 4 +: 4] <= (sums [c] + 8'd8) >> 4;
        end
        finished_address <= address_tags [3];
        glow_address <= finished_address;
        if (write_glow) begin
            glow00 [glow_address] <= blurred;
            glow01 [glow_address] <= blurred;
            glow10 [glow_address] <= blurred;
            glow11 [glow_address] <= blurred;
        end
    end

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            px <= 0;
            py <= 0;
            old_de <= 0;
            hpeak <= 0;
            active <= 0;
            mode <= 0;
            gain <= 1;
            cut <= 1;
            width <= WIDTH0;
            height <= HEIGHT0;
            gw <= (WIDTH0 + 15) / 16;
            gh <= (HEIGHT0 + 15) / 16;
            ready <= 0;
            deadline_fault <= 0;
            running <= 0;
            feeding <= 0;
            tap <= 0;
            bx <= 0;
            by <= 0;
            valid_tags <= 0;
            inside_tags <= 0;
            last_tags <= 0;
            sum_last <= 0;
            write_glow <= 0;
            write_final <= 0;
        end else begin
            old_de <= de;
            valid_tags <= { valid_tags [2: 0], feeding };
            inside_tags <= { inside_tags [2: 0], sx >= 0 && sx < gw && sy >= 0 && sy < gh };
            last_tags <= { last_tags [3: 0], feeding && tap == 8 && bx == gw - 1 && by == gh - 1 };
            sum_last <= valid_tags [3] && tap_tags [3] == 8;
            write_glow <= sum_last;
            write_final <= last_tags [4];
            if (frame_start) begin
                px <= de ? 1: 0;
                py <= 0;
                active <= enable;
                mode <= output_720;
                gain <= strength;
                cut <= threshold;
                width <= output_720 ? WIDTH1: WIDTH0;
                height <= output_720 ? HEIGHT1: HEIGHT0;
                gw <= output_720 ? (WIDTH1 + 15) / 16: (WIDTH0 + 15) / 16;
                gh <= output_720 ? (HEIGHT1 + 15) / 16: (HEIGHT0 + 15) / 16;
                if (! enable || ! active || mode != output_720 || cut != threshold || gain != strength || running) ready <= 0;
                if (running) begin
                    deadline_fault <= 1;
                    running <= 0;
                    feeding <= 0;
                    valid_tags <= 0;
                    sum_last <= 0;
                    write_glow <= 0;
                    last_tags <= 0;
                    write_final <= 0;
                end
            end else if (de) px <= px + 1'b1;
            else if (old_de) begin
                px <= 0;
                py <= py + 1'b1;
            end
            if (cap_de) hpeak <= row_peak;
            if (image_end && active) begin
                running <= 1;
                feeding <= 1;
                ready <= 0;
                tap <= 0;
                bx <= 0;
                by <= 0;
            end
            else if (feeding && ! frame_start) begin
                if (tap == 8) begin
                    tap <= 0;
                    if (bx == gw - 1) begin
                        bx <= 0;
                        by <= by + 1'b1;
                        if (by == gh - 1) feeding <= 0;
                    end
                    else bx <= bx + 1'b1;
                end else tap <= tap + 1'b1;
            end
            if (write_glow && write_final && ! frame_start) begin
                running <= 0;
                ready <= 1;
            end
        end
    end
    // Tile centers lie at x/y=8+16*n. Clamp interpolation at the frame edges.
    reg [11: 0] ux, uy;
    wire [7: 0] last_x = gw - 8'd1, last_y = gh - 8'd1;
    wire [7: 0] gx = ux [11: 4] >= last_x ? last_x: ux [11: 4], gy = uy [11: 4] >= last_y ? last_y: uy [11: 4];
    wire [7: 0] nx = ux [11: 4] >= last_x ? last_x: ux [11: 4] + 8'd1, ny = uy [11: 4] >= last_y ? last_y: uy [11: 4] + 8'd1;
    reg [13: 0] a00, a01, a10, a11;
    reg [3: 0] fx2, fy2;
    reg [1: 0] glow_enable_pipe;

    always @ (posedge clk) begin
        ux <= cx < 8 ? 12'd0: cx - 12'd8;
        uy <= cy < 8 ? 12'd0: cy - 12'd8;
        a00 <= { gy [6: 0], gx [6: 0] };
        a01 <= { gy [6: 0], nx [6: 0] };
        a10 <= { ny [6: 0], gx [6: 0] };
        a11 <= { ny [6: 0], nx [6: 0] };
        fx2 <= ux [3: 0];
        fy2 <= uy [3: 0];
        glow_enable_pipe <= { glow_enable_pipe [0], active && ready && (! frame_start || (enable && mode == output_720 && gain == strength && cut == threshold)) };
    end
    reg [11: 0] q00, q01, q10, q11;
    reg [3: 0] wx, wy;
    reg use_glow;
    (* altera_attribute = "-name AUTO_PACKED_REGISTERS_STRATIXII OFF" *) reg [11: 0] hold00, hold01, hold10, hold11;
    reg [3: 0] wx_hold, wy_hold, wy_product, wy_top;
    reg [4: 0] inverse_wx_hold, inverse_wy_top;
    reg use_hold, use_product;
    reg [7: 0] hp00 [0: 2], hp01 [0: 2], hp10 [0: 2], hp11 [0: 2];
    reg [11: 0] vp0 [0: 2], vp1 [0: 2];
    reg [7: 0] top [0: 2], bottom [0: 2];
    reg [11: 0] interpolated [0: 2];
    reg [47: 0] scaled;
    reg [12: 0] gain_half [0: 2], gain_one [0: 2], gain_mid [0: 2], gain_double [0: 2];
    reg [23: 0] base_pipe [0: 9];
    reg [LATENCY - 1: 0] dep, hsp, vsp, uip;
    reg [23: 0] ui_pipe [0: LATENCY - 1];

    always @ (posedge clk) begin
        q00 <= glow00 [a00];
        q01 <= glow01 [a01];
        q10 <= glow10 [a10];
        q11 <= glow11 [a11];
        wx <= fx2;
        wy <= fy2;
        hold00 <= q00;
        hold01 <= q01;
        hold10 <= q10;
        hold11 <= q11;
        wx_hold <= wx;
        inverse_wx_hold <= 5'd16 - { 1'b0, wx };
        wy_hold <= wy;
        wy_product <= wy_hold;
        wy_top <= wy_product;
        inverse_wy_top <= 5'd16 - { 1'b0, wy_product };
        use_hold <= use_glow;
        use_product <= use_hold;
        use_glow <= glow_enable_pipe [1];
        for (integer c = 0; c < 3; c = c + 1) begin
            hp00 [c] <= hold00 [c * 4 +: 4] * inverse_wx_hold;
            hp01 [c] <= hold01 [c * 4 +: 4] * wx_hold;
            hp10 [c] <= hold10 [c * 4 +: 4] * inverse_wx_hold;
            hp11 [c] <= hold11 [c * 4 +: 4] * wx_hold;
            top [c] <= use_product ? hp00 [c] + hp01 [c]: 0;
            bottom [c] <= use_product ? hp10 [c] + hp11 [c]: 0;
            vp0 [c] <= top [c] * inverse_wy_top;
            vp1 [c] <= bottom [c] * wy_top;
            interpolated [c] <= vp0 [c] + vp1 [c];
            // Interpolation is nibble*256; expand by 16 and apply 8/16/24/32 gain.
            gain_half [c] <= interpolated [c] >> 1;
            gain_one [c] <= interpolated [c];
            gain_mid [c] <= { 1'b0, interpolated [c] } + { 2'b0, interpolated [c] [11: 1] };
            gain_double [c] <= { interpolated [c], 1'b0 };
            case (gain)
                0: scaled [c * 16 +: 16] <= gain_half [c];
                1: scaled [c * 16 +: 16] <= gain_one [c];
                2: scaled [c * 16 +: 16] <= gain_mid [c];
                3: scaled [c * 16 +: 16] <= gain_double [c];
            endcase
        end
        base_pipe [0] <= scene_rgb;
        for (integer i = 1; i < 10; i = i + 1) base_pipe [i] <= base_pipe [i - 1];
        ui_pipe [0] <= ui_rgb;
        for (integer i = 1; i < LATENCY; i = i + 1) ui_pipe [i] <= ui_pipe [i - 1];
    end

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            dep <= 0;
            hsp <= 0;
            vsp <= 0;
            uip <= 0;
        end
        else begin
            dep <= { dep [LATENCY - 2: 0], de };
            hsp <= { hsp [LATENCY - 2: 0], hs };
            vsp <= { vsp [LATENCY - 2: 0], vs };
            uip <= { uip [LATENCY - 2: 0], ui_mask };
        end
    end
    wire [23: 0] limited;
    isevision_fb_bloom_limit limiter (.clk,.rst (! reset_n),.valid (1'b1),.base (base_pipe [9]),.glow (scaled),
    .rgb (limited),.valid_out ());
    assign rgb = uip [LATENCY - 1] ? ui_pipe [LATENCY - 1]: limited;
    assign out_de = dep [LATENCY - 1];
    assign out_hs = hsp [LATENCY - 1];
    assign out_vs = vsp [LATENCY - 1];
endmodule

// Exact soft limiter for the faster HDMI clock: 20 cycles. Subtraction and
// borrow selection occupy separate cycles in each quotient-bit stage.

module isevision_fb_bloom_limit (input wire clk, rst, valid, input wire [23: 0] base, input wire [47: 0] glow,
    output reg [23: 0] rgb, output wire valid_out);
    reg [19: 0] valid_pipe;
    reg [23: 0] bp [0: 18];

    always @ (posedge clk) begin
        if (rst) valid_pipe <= 0;
        else valid_pipe <= { valid_pipe [18: 0], valid };
        bp [0] <= base;
        for (integer i = 1; i < 19; i = i + 1) bp [i] <= bp [i - 1];
    end
    assign valid_out = valid_pipe [19];
    genvar c, k;
    generate for (c = 0; c < 3; c = c + 1) begin: channel
            reg [7: 0] inv;
            reg [12: 0] g, d0, d1;
            reg [20: 0] product;
            reg [20: 0] remainder [0: 8];
            reg [12: 0] divisor [0: 8];
            reg [7: 0] quotient [0: 8];

            always @ (posedge clk) begin
                inv <= 8'd255 - base [c * 8 +: 8];
                g <= glow [c * 16 +: 13];
                d0 <= 13'd2040 + glow [c * 16 +: 13];
                product <= inv * g;
                d1 <= d0;
                remainder [0] <= product + { 9'd0, d1 [12: 1] };
                divisor [0] <= d1;
                quotient [0] <= 0;
                rgb [c * 8 +: 8] <= bp [18] [c * 8 +: 8] + quotient [8];
            end
            for (k = 0; k < 8; k = k + 1) begin: divide
                reg [21: 0] difference;
                reg [20: 0] previous;
                reg [12: 0] d;
                reg [7: 0] q;
                wire [20: 0] trial = { 8'd0, divisor [k] } << (7 - k);

                always @ (posedge clk) begin
                    difference <= { 1'b0, remainder [k] } - { 1'b0, trial };
                    previous <= remainder [k];
                    d <= divisor [k];
                    q <= quotient [k];
                    remainder [k + 1] <= difference [21] ? previous: difference [20: 0];
                    quotient [k + 1] <= q | (difference [21] ? 8'd0: (8'd1 << (7 - k)));
                    divisor [k + 1] <= d;
                end
            end
        end
    endgenerate
endmodule

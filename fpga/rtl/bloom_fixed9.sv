// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Fixed-coefficient bloom arithmetic
//
// Use the established fixed filter coefficients and staged arithmetic. The helper modules in
// this file provide pipeline delay and clamping as well as filtering. Arithmetic widths and
// saturation behavior are visible image behavior, not formatting details.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

`default_nettype none
// Generic fixed-profile RGB888 bloom. R=9/r=2; factory settings are T=140,G=125.
// Frame dimensions/settings must remain stable until the padded raster drains.
// Input grid: P=width+82, Q>=height+19. Width >=16; all state stalls with ce.

module bloom_slot_delay # (parameter BITS = 24, DEPTH = 9000) (
    input wire clk, rst, ce, input wire [13: 0] stages, input wire [BITS - 1: 0] din,
    output wire [BITS - 1: 0] dout);
    localparam AW = $clog2 (DEPTH);
    reg [AW - 1: 0] wp;
    reg [13: 0] filled;
    wire [14: 0] back = stages - 1'b1;
    wire [14: 0] rp = wp >= back ? wp - back: wp + DEPTH - back;
    wire [BITS - 1: 0] read_q;
    reg valid_q;
    assign dout = valid_q ? read_q: { BITS { 1'b0 } };
    // Explicit simple-dual-port M10K avoids Quartus moving the validity mux
    // into the RAM read and expanding this delay into fabric registers.
    `ifdef SYNTHESIS
    altsyncram # (.operation_mode ("DUAL_PORT"),.intended_device_family ("Cyclone V"),
    .ram_block_type ("M10K"),.width_a (BITS),.width_b (BITS),.widthad_a (AW),.widthad_b (AW),
    .numwords_a (DEPTH),.numwords_b (DEPTH),.width_byteena_a (1),
    .address_reg_b ("CLOCK0"),.outdata_reg_b ("UNREGISTERED"),
    .read_during_write_mode_mixed_ports ("DONT_CARE")) delay_ram (
    .clock0 (clk),.clocken0 (ce && ! rst),.address_a (wp),.data_a (din),.wren_a (1'b1),
    .address_b (rp [AW - 1: 0]),.q_b (read_q),.rden_b (1'b1),.byteena_a (1'b1),
    .aclr0 (1'b0),.aclr1 (1'b0),.addressstall_a (1'b0),.addressstall_b (1'b0));
    `else
    reg [BITS - 1: 0] mem [0: DEPTH - 1];
    reg [BITS - 1: 0] simulated_q;
    assign read_q = simulated_q;

    always @ (posedge clk) if (ce && ! rst) begin
        mem [wp] <= din;
        simulated_q <= mem [rp];
    end
    `endif

    always @ (posedge clk) begin
        if (rst) begin
            wp <= 0;
            filled <= 0;
            valid_q <= 0;
        end
        else if (ce) begin
            valid_q <= filled >= stages - 1;
            wp <= wp == DEPTH - 1 ? 0: wp + 1'b1;
            if (filled < DEPTH) filled <= filled + 1'b1;
        end
    end
endmodule

module bloom_emit # (parameter ADJUSTABLE = 0, THRESHOLD = 140, LUT_FILE = "rtl/bloom-rgb444.mem") (
    input wire clk, rst, ce, input wire [1: 0] threshold_select, input wire [23: 0] rgb, input wire signed [11: 0] x,
    y,
    output reg [38: 0] emission, output reg signed [11: 0] ox, oy);
    localparam DEN = 8 * (255 - THRESHOLD), RECIP = (16777216 + DEN - 1) / DEN;
    // Controls are latched for the complete descriptor by the memory engine.
    wire [7: 0] threshold_value = ADJUSTABLE ? (threshold_select == 0 ? 8'd108: threshold_select == 1 ? 8'd140: threshold_select == 2 ? 8'd172: 8'd204): THRESHOLD;
    wire [10: 0] denominator = ADJUSTABLE ? (threshold_select == 0 ? 11'd1176: threshold_select == 1 ? 11'd920: threshold_select == 2 ? 11'd664: 11'd408): DEN;
    wire [15: 0] reciprocal = ADJUSTABLE ? (threshold_select == 0 ? 16'd14267: threshold_select == 1 ? 16'd18237: threshold_select == 2 ? 16'd25267: 16'd41121): RECIP;
    (* ramstyle = "M10K" *) reg [7: 0] lut [0: 4095];
    initial $readmemh (LUT_FILE, lut);
    wire [7: 0] peak = rgb [23: 16] > rgb [15: 8] ? (rgb [23: 16] > rgb [7: 0] ? rgb [23: 16]: rgb [7: 0]): (rgb [15: 8] > rgb [7: 0] ? rgb [15: 8]: rgb [7: 0]);
    reg [7: 0] u1, d1, d2;
    reg [23: 0] p1;
    reg [15: 0] pu2 [0: 2];
    reg [23: 0] num3 [0: 2], num4 [0: 2];
    reg [48: 0] prod4 [0: 2];
    reg [24: 0] quotient5 [0: 2];
    reg [35: 0] back5 [0: 2];
    reg [23: 0] num5 [0: 2];
    reg signed [11: 0] xp [0: 4], yp [0: 4];

    always @ (posedge clk) if (ce) begin
        u1 <= lut [{ rgb [23: 20], rgb [15: 12], rgb [7: 4] }];
        p1 <= rgb;
        d1 <= peak > threshold_value ? peak - threshold_value: 0;
        d2 <= d1;
        for (integer c = 0; c < 3; c = c + 1) begin
            pu2 [c] <= p1 [c * 8 +: 8] * u1;
            num3 [c] <= pu2 [c] * d2 + (denominator >> 1);
            prod4 [c] <= num3 [c] * reciprocal;
            num4 [c] <= num3 [c];
            quotient5 [c] <= prod4 [c] >> 24;
            back5 [c] <= (prod4 [c] >> 24) * denominator;
            num5 [c] <= num4 [c];
            emission [c * 13 +: 13] <= back5 [c] > num5 [c] ? quotient5 [c] - 1'b1: quotient5 [c];
        end
    end

    always @ (posedge clk) begin
        if (rst) begin
            for (integer i = 0; i < 5; i = i + 1) begin
                xp [i] <= - 1024;
                yp [i] <= - 1024;
            end
            ox <= - 1024;
            oy <= - 1024;
        end
        else if (ce) begin
            xp [0] <= x;
            yp [0] <= y;
            for (integer i = 1; i < 5; i = i + 1) begin
                xp [i] <= xp [i - 1];
                yp [i] <= yp [i - 1];
            end
            ox <= xp [4];
            oy <= yp [4];
        end
    end
endmodule

module bloom_mix # (parameter GAIN = 125) (input wire clk, rst, ce, enabled,
    input wire valid, input wire signed [11: 0] x, y, input wire [23: 0] base,
    input wire [38: 0] near_rgb, far_rgb, output reg [23: 0] rgb,
    output wire valid_out, output wire [9: 0] x_out, y_out);
    reg [20: 0] weighted [0: 2];
    reg [28: 0] num2 [0: 2], num3 [0: 2], num4 [0: 2];
    reg [44: 0] prod3 [0: 2];
    reg [15: 0] glow5 [0: 2], q4 [0: 2];
    reg [31: 0] back4 [0: 2];
    reg [38: 0] near0, far0;
    reg [23: 0] p [0: 14];
    reg [15: 0] vp, ep;
    reg [9: 0] xp [0: 15], yp [0: 15];
    reg [15: 0] denom [0: 7] [0: 2];
    reg [23: 0] remn [0: 8] [0: 2];
    reg [7: 0] quotient [0: 8] [0: 2];
    assign valid_out = vp [15];
    assign x_out = xp [15];
    assign y_out = yp [15];

    always @ (posedge clk) begin
        if (rst) begin
            vp <= 0;
            ep <= 0;
        end
        else if (ce) begin
            vp <= { vp [14: 0], valid };
            ep <= { ep [14: 0], enabled };
        end
        if (ce) begin
            near0 <= near_rgb;
            far0 <= far_rgb;
            p [0] <= base;
            for (integer i = 1; i < 15; i = i + 1) p [i] <= p [i - 1];
            xp [0] <= x;
            yp [0] <= y;
            for (integer i = 1; i < 16; i = i + 1) begin
                xp [i] <= xp [i - 1];
                yp [i] <= yp [i - 1];
            end
        end
    end
    genvar c, s;
    generate for (c = 0; c < 3; c = c + 1) begin: channel
            wire [15: 0] q0 = prod3 [c] >> 29;
            wire [15: 0] d = 16'd2040 + glow5 [c];

            always @ (posedge clk) if (ce) begin
                weighted [c] <= near0 [c * 13 +: 13] * 21'd92 + far0 [c * 13 +: 13] * 21'd118;
                num2 [c] <= weighted [c] * GAIN + 29'd5000;
                prod3 [c] <= num2 [c] * 16'd53688;
                num3 [c] <= num2 [c];
                // Keep reciprocal correction out of the multiplier's output cycle.
                q4 [c] <= q0;
                back4 [c] <= q0 * 16'd10000;
                num4 [c] <= num3 [c];
                glow5 [c] <= back4 [c] > num4 [c] ? q4 [c] - 1'b1: q4 [c];
                denom [0] [c] <= d;
                remn [0] [c] <= (8'd255 - p [5] [c * 8 +: 8]) * glow5 [c] + (d >> 1);
                quotient [0] [c] <= 0;
                rgb [c * 8 +: 8] <= ep [14] ? p [14] [c * 8 +: 8] + quotient [8] [c]: p [14] [c * 8 +: 8];
            end
            for (s = 0; s < 8; s = s + 1) begin: divide
                wire [23: 0] trial = { 8'd0, denom [s] [c] } << (7 - s);

                always @ (posedge clk) if (ce) begin
                    remn [s + 1] [c] <= remn [s] [c] >= trial ? remn [s] [c] - trial: remn [s] [c];
                    quotient [s + 1] [c] <= quotient [s] [c] | (remn [s] [c] >= trial ? (8'd1 << (7 - s)): 8'd0);
                end
                if (s < 7)

                always @ (posedge clk) if (ce) denom [s + 1] [c] <= denom [s] [c];
            end
        end
    endgenerate
endmodule

module bloom_fixed9 # (parameter MAX_W = 384, THRESHOLD = 140, GAIN = 125, LUT_FILE = "rtl/bloom-rgb444.mem") (
    input wire clk, rst, ce, enabled, input wire [9: 0] width, height,
    input wire signed [11: 0] x, y, input wire [23: 0] rgb,
    output wire [23: 0] rgb_out, output wire valid_out, output wire [9: 0] x_out, y_out);
    wire [38: 0] emission;
    wire signed [11: 0] ex, ey;
    bloom_emit # (.THRESHOLD (THRESHOLD),.LUT_FILE (LUT_FILE)) emit_i (.clk,.rst,.ce,.rgb,.x,.y,.emission,
    .ox (ex),.oy (ey));
    wire [38: 0] stage [0: 1] [0: 4];
    wire signed [11: 0] sx [0: 1] [0: 4], sy [0: 1] [0: 4];
    genvar b, s;
    generate for (b = 0; b < 2; b = b + 1) begin: branch
            assign stage [b] [0] = emission;
            assign sx [b] [0] = ex;
            assign sy [b] [0] = ey;
            for (s = 0; s < 4; s = s + 1) begin: box
                bloom_box # (.R (b == 0 ? 2: 9),.VERTICAL (s % 2),.MAX_W (MAX_W)) box_i (.clk,.rst,.ce,.width,.height,
                .x (sx [b] [s]),.y (sy [b] [s]),.pixel (stage [b] [s]),.ox (sx [b] [s + 1]),.oy (sy [b] [s + 1]),
                .result (stage [b] [s + 1]));
            end
        end
    endgenerate
    wire [13: 0] line_slots = { 4'd0, width } + 14'd82;
    reg [13: 0] near_delay, base_delay;
    // Configuration settles while history validity is primed; do not place the
    // width multiplication in the RAM's per-pixel circular-address timing path.

    always @ (posedge clk) if (rst || ce) begin
        near_delay <= 14 * line_slots + 14;
        base_delay <= 18 * line_slots + 18 + 30;
    end
    wire [38: 0] aligned_near;
    wire [23: 0] aligned_base;
    bloom_slot_delay # (.BITS (39),.DEPTH (14 * (MAX_W + 82) + 32)) near_align (.clk,.rst,.ce,.stages (near_delay),
    .din (stage [0] [4]),.dout (aligned_near));
    bloom_slot_delay # (.BITS (24),.DEPTH (18 * (MAX_W + 82) + 64)) base_align (.clk,.rst,.ce,.stages (base_delay),
    .din (rgb),.dout (aligned_base));
    wire active = sx [1] [4] >= 0 && sx [1] [4] < $signed ({ 2'd0, width }) && sy [1] [4] >= 0 && sy [1] [4] < $signed ({ 2'd0,
    height });
    bloom_mix # (.GAIN (GAIN)) mix_i (.clk,.rst,.ce,.enabled,.valid (active),.x (sx [1] [4]),.y (sy [1] [4]),
    .base (aligned_base),
    .near_rgb (aligned_near),.far_rgb (stage [1] [4]),.rgb (rgb_out),.valid_out,.x_out,.y_out);
endmodule
`default_nettype wire

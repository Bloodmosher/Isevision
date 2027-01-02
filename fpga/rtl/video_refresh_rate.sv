// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Refresh-rate display measurement
//
// Measure cadence for the on-screen refresh display. This observation is separate from the
// adaptive rate matcher that programs the PLL, so display formatting does not feed back into
// clock control.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Average eight observed periods, then divide in the reference domain.
// No combinational divider or arithmetic on the pixel-clock path.

module video_refresh_rate # (parameter [39: 0] REF_HZ = 40'd50000000) (
    input wire clk, reset_n, enable, observation, input wire [31: 0] ticks,
    output reg valid, output reg [19: 0] bcd);
    reg [34: 0] sum;
    reg [2: 0] samples;
    reg [1: 0] state;
    reg [39: 0] quotient, divisor;
    reg [40: 0] remainder;
    reg [5: 0] count;
    reg [19: 0] binary, decimal;
    wire [34: 0] total = sum + { 3'd0, ticks };
    wire [40: 0] shifted = { remainder [39: 0], quotient [39] };
    wire subtract = shifted >= { 1'b0, divisor };
    reg [19: 0] adjusted;
    integer j;

    always @ * begin
        adjusted = decimal;
        for (j = 0; j < 5; j = j + 1) if (decimal [j * 4 +: 4] >= 5) adjusted [j * 4 +: 4] = decimal [j * 4 +: 4] + 4'd3;
    end

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            valid <= 0;
            bcd <= 0;
            sum <= 0;
            samples <= 0;
            state <= 0;
            quotient <= 0;
            divisor <= 0;
            remainder <= 0;
            count <= 0;
            binary <= 0;
            decimal <= 0;
        end
        else if (! enable) begin
            valid <= 0;
            sum <= 0;
            samples <= 0;
            state <= 0;
        end
        else begin
            case (state)
                0: if (observation && ticks != 0) begin
                    if (samples == 7) begin
                        sum <= 0;
                        samples <= 0;
                        divisor <= { 5'd0, total };
                        quotient <= REF_HZ * 40'd800 + { 6'd0, total [34: 1] };
                        remainder <= 0;
                        count <= 40;
                        state <= 1;
                    end else begin
                        sum <= total;
                        samples <= samples + 1'b1;
                    end
                end
                1: begin
                    remainder <= subtract ? shifted - { 1'b0, divisor }: shifted;
                    quotient <= { quotient [38: 0], subtract };
                    count <= count - 1'b1;
                    if (count == 1) state <= 2;
                end
                2: begin
                    if (quotient > 99999) begin
                        valid <= 0;
                        state <= 0;
                    end
                    else begin
                        binary <= quotient [19: 0];
                        decimal <= 0;
                        count <= 20;
                        state <= 3;
                    end
                end
                3: begin
                    decimal <= { adjusted [18: 0], binary [19] };
                    binary <= binary << 1;
                    count <= count - 1'b1;
                    if (count == 1) begin
                        bcd <= { adjusted [18: 0], binary [19] };
                        valid <= 1;
                        state <= 0;
                    end
                end
            endcase
        end
    end
endmodule

// Synchronize a once-per-output-frame toggle, measure periods using 50 MHz.

module video_output_meter # (parameter integer TIMEOUT = 100000000) (
    input wire clk, reset_n, frame_toggle, output reg observation, output reg [31: 0] ticks,
    output wire valid);
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] frame_sync;
    reg last, seen;
    reg [31: 0] elapsed;
    assign valid = seen && elapsed < TIMEOUT;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            frame_sync <= 0;
            last <= 0;
            seen <= 0;
            elapsed <= 0;
            observation <= 0;
            ticks <= 0;
        end
        else begin
            frame_sync <= { frame_sync [1: 0], frame_toggle };
            last <= frame_sync [2];
            observation <= 0;
            if (elapsed < TIMEOUT) elapsed <= elapsed + 1'b1;
            if (frame_sync [2] != last) begin
                elapsed <= 0;
                seen <= 1;
                if (valid) begin
                    ticks <= elapsed + 1'b1;
                    observation <= 1;
                end
            end
        end
    end
endmodule

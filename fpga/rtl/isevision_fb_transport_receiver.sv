// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Legacy command transport
//
// Recognize and assemble transport-level command data before higher-level display
// interpretation. Preserve the accepted-word pulse timing and exact bit ordering; software
// compatibility depends on those details.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Transport-layer receiver, NOT yet connected to live GPIO or framebuffer writes.
// Boundary adapter must supply normalized pixel strobes and start_window at the
// cycle BEFORE the first symbol of the selected window (start has priority).
// Control: lores pixel strobes. Payload: hires pixel strobes.
// CLOCK_HIGH_START is an explicit unverified Copper/bitplane phase hypothesis.

module isevision_fb_transport_receiver # (parameter integer CLOCK_HIGH_START = 12) (
    input wire clk, reset_n, frame_start, start_window, symbol_valid,
    input wire [1: 0] window_kind, // 0 control, 1 register, 2 image, 3 ignore
    input wire [1: 0] register_row, // 0..2, relative to qualified control line
    input wire [23: 0] rgb,
    output reg control_valid, byte_valid, error,
    output reg [19: 0] control_word,
    output reg [7: 0] data,
    output reg [9: 0] byte_index,
    output reg [1: 0] byte_kind,
    output wire [5: 0] component_enables,
    output wire field_select,
    output reg qualified
    );
    assign component_enables = qualified ? control_word [17: 12]: 6'd0;
    assign field_select = control_word [8];
    reg [1: 0] kind, row;
    reg [9: 0] count;
    reg [15: 0] control_samples;
    reg [19: 0] shift_control;
    reg bad_control, blocked;
    reg [3: 0] high;
    wire [3: 0] nibble = { rgb [23], rgb [15], rgb [7], rgb [4] };

    function automatic [15: 0] pattern (input bit value);
        integer k;
        reg [15: 0] plane;
        begin
            plane = value ? 16'h8000: 16'h0004;
            for (k = 0; k < 16; k = k + 1)
            pattern [15 - k] = (((k + 16 - CLOCK_HIGH_START) % 16) < 8) && ! plane [15 - k];
        end
    endfunction
    wire [15: 0] assembled = { control_samples [14: 0], rgb [4] };
    wire is_one = assembled == pattern (1'b1);
    wire is_zero = assembled == pattern (1'b0);
    wire [19: 0] next_control = { shift_control [18: 0], is_one };
    wire pure_blue = (rgb [23: 5] == 0);
    wire [9: 0] reg_index = { row, 8'd0 } + ({ 8'd0, row } << 3) + (count >> 3) * 3 + ((count [2: 0] - 2) >> 1);
    // 88 groups/line x 3 bytes. Palette = 771 bytes, CoPro = 291 incl pad.
    wire within_register_limit = reg_index < (control_word [5] ? 10'd291: 10'd771);

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            control_valid <= 0;
            byte_valid <= 0;
            error <= 0;
            control_word <= 0;
            data <= 0;
            byte_index <= 0;
            byte_kind <= 3;
            qualified <= 0;
            kind <= 3;
            row <= 0;
            count <= 0;
            control_samples <= 0;
            shift_control <= 0;
            bad_control <= 0;
            blocked <= 1;
            high <= 0;
        end else begin
            control_valid <= 0;
            byte_valid <= 0;
            error <= 0;
            if (frame_start) begin
                qualified <= 0;
                kind <= 3;
                blocked <= 1;
                count <= 0;
            end
            else if (start_window) begin
                kind <= window_kind;
                row <= register_row;
                count <= 0;
                blocked <= 0;
                high <= 0;
                control_samples <= 0;
                shift_control <= 0;
                bad_control <= 0;
                if (window_kind == 0) qualified <= 0;
            end else if (symbol_valid && ! blocked) begin
                if (kind == 0) begin
                    control_samples <= assembled;
                    if (! pure_blue) bad_control <= 1;
                    if (count [3: 0] == 15) begin
                        shift_control <= next_control;
                        if (! is_one && ! is_zero) bad_control <= 1;
                        if (count == 319) begin
                            blocked <= 1;
                            if (! bad_control && pure_blue && (is_one || is_zero) && next_control [3: 0] == 5) begin
                                control_word <= next_control;
                                control_valid <= 1;
                                qualified <= 1;
                            end else begin
                                error <= 1;
                                qualified <= 0;
                            end
                        end
                    end
                    count <= count + 1'b1;
                end else if (kind == 1 && qualified && row < 3) begin
                    if (count < 704) begin
                        if (count [2: 0] < 2) begin
                            if (nibble != 15) begin
                                blocked <= 1;
                                qualified <= 0;
                                error <= 1;
                            end
                        end else if (! count [0]) high <= nibble;
                        else if (control_word [4] && within_register_limit) begin
                            data <= { high, nibble };
                            byte_valid <= 1;
                            byte_kind <= 1;
                            byte_index <= reg_index;
                        end
                        count <= count + 1'b1;
                    end else blocked <= 1;
                end else if (kind == 2 && qualified) begin
                    if (count < 736) begin
                        if (! count [0]) high <= ~ nibble;
                        else if (| control_word [17: 12]) begin
                            data <= { high, ~ nibble };
                            byte_valid <= 1;
                            byte_kind <= 2;
                            byte_index <= count >> 1;
                        end
                        count <= count + 1'b1;
                    end else blocked <= 1;
                end
            end
        end
    end
endmodule

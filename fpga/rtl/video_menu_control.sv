// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Menu state and settings
//
// Translate button events into navigation and setting changes. Saved settings, reset defaults
// and live adjustments share the same control outputs. The menu changes policy; it does not
// directly access memory or reconfigure a PLL without the corresponding downstream handshake.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// 50 MHz domain. Volatile settings; page 0=root, 1=scaling, 2=diagnostics, 3=settings.

module video_menu_control # (parameter BLOOM_ADJUST = 0, BLOOM_DIAGNOSTIC = 0, BLOOM_CONTROL = 0,
    ISEVISION_FB_OBSERVER = 0, MULTI_OUTPUT = 0, CONFIRM_CYCLES = 1000000000, SECOND_CYCLES = 50000000) (input wire clk,
    reset_n, short_press, long_press,
    input wire trace_busy, output reg trace_request,
    input wire settings_busy, apply_settings, input wire [8 + (BLOOM_ADJUST ? 5: 0): 0] loaded_settings,
    output reg [1: 0] bloom_strength, bloom_threshold, output reg bloom_buffer_test, output reg show_commands,
    output reg logo_enabled, output reg diag_clear, output reg isevision_fb_debug, isevision_fb_clear,
    output reg load_request, save_request,
    output reg output_720, saved_720, output reg [7: 0] countdown_bcd,
    output reg opened, output reg [2: 0] submenu, output reg [2: 0] selected,
    output reg integer_mode, output reg [1: 0] pixel_width,
    output reg diagnostics, refresh_counter, output reg [1: 0] counter_corner);
    reg [29: 0] confirm_timer;
    localparam SECONDS = (CONFIRM_CYCLES + SECOND_CYCLES - 1) / SECOND_CYCLES;
    localparam [7: 0] INITIAL_BCD = ((SECONDS / 10) << 4) | (SECONDS % 10);
    localparam FIRST_SECOND = CONFIRM_CYCLES - (SECONDS - 1) * SECOND_CYCLES;
    localparam SECOND_BITS = SECOND_CYCLES > 1 ? $clog2 (SECOND_CYCLES): 1;
    reg [SECOND_BITS - 1: 0] second_timer;
    wire trial = submenu == 5;
    // Bloom is the second main-menu item. Legacy navigation is unchanged when absent.
    wire [2: 0] root_selection = selected - ((BLOOM_CONTROL && selected > 1) ? 3'd1: 3'd0);

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            bloom_strength <= 1;
            bloom_threshold <= 1;
            bloom_buffer_test <= 0;
            show_commands <= 0;
            isevision_fb_debug <= 0;
            trace_request <= 0;
            isevision_fb_clear <= 0;
            diag_clear <= 0;
            logo_enabled <= ! BLOOM_CONTROL;
            output_720 <= 0;
            saved_720 <= 0;
            confirm_timer <= 0;
            countdown_bcd <= 0;
            second_timer <= 0;
            opened <= 0;
            submenu <= 0;
            selected <= 0;
            integer_mode <= 0;
            pixel_width <= 0;
            diagnostics <= 0;
            refresh_counter <= 0;
            counter_corner <= 0;
            load_request <= 0;
            save_request <= 0;
        end
        else begin
            trace_request <= 0;
            isevision_fb_clear <= 0;
            diag_clear <= 0;
            load_request <= 0;
            save_request <= 0;
            if (trial && confirm_timer != 0) begin
                confirm_timer <= confirm_timer - 1'b1;
                if (second_timer == 0) begin
                    second_timer <= SECOND_CYCLES - 1;
                    countdown_bcd <= countdown_bcd [3: 0] == 0 ? { countdown_bcd [7: 4] - 4'd1, 4'd9 }: countdown_bcd - 8'd1;
                end else second_timer <= second_timer - 1'b1;
            end
            if (trial && confirm_timer == 0) begin
                countdown_bcd <= 0;
                output_720 <= saved_720;
                submenu <= 4;
                selected <= 0;
            end
            else if (MULTI_OUTPUT && long_press && ! opened) begin
                output_720 <= 0;
                saved_720 <= 0;
            end
            else if (apply_settings) begin
                if (BLOOM_ADJUST) begin
                    logo_enabled <= loaded_settings [9];
                    bloom_strength <= loaded_settings [11: 10];
                    bloom_threshold <= loaded_settings [13: 12];
                    bloom_buffer_test <= 0;
                end
                else if (! BLOOM_CONTROL) logo_enabled <= ! loaded_settings [8];
                output_720 <= MULTI_OUTPUT && loaded_settings [7];
                if (MULTI_OUTPUT && opened && loaded_settings [7] != output_720) begin
                    submenu <= 5;
                    selected <= 0;
                    confirm_timer <= CONFIRM_CYCLES - 1;
                    countdown_bcd <= INITIAL_BCD;
                    second_timer <= FIRST_SECOND - 1;
                end
                else saved_720 <= MULTI_OUTPUT && loaded_settings [7];
                { diagnostics, refresh_counter, counter_corner, integer_mode, pixel_width } <= loaded_settings [6: 0];
            end

            else if (short_press) begin
                if (! opened) begin
                    opened <= 1;
                    submenu <= 0;
                    selected <= 0;
                end
                else selected <= selected == (submenu == 7 ? 5: submenu == 6 ? 5: submenu == 2 ? 5: submenu == 5 ? 1: submenu == 4 ? 3: submenu == 0 ? ((MULTI_OUTPUT ? 4: 3) + (ISEVISION_FB_OBSERVER ? 1: 0) + (BLOOM_CONTROL ? 1: 0)): (submenu == 3 && BLOOM_CONTROL ? 3: 4)) ? 0: selected + 1'b1;
            end else if (long_press && opened) begin
                if (BLOOM_CONTROL && submenu == 0 && selected == 1) begin
                    if (BLOOM_ADJUST) begin
                        submenu <= 7;
                        selected <= 0;
                    end
                    else if (BLOOM_DIAGNOSTIC && logo_enabled && ! bloom_buffer_test) bloom_buffer_test <= 1;
                    else begin
                        logo_enabled <= ~ logo_enabled;
                        bloom_buffer_test <= 0;
                    end
                end
                else case (submenu)
                    0: case (root_selection)
                        0: begin
                            submenu <= 1;
                            selected <= 0;
                        end
                        1: begin
                            submenu <= 2;
                            selected <= 0;
                        end
                        2: begin
                            submenu <= MULTI_OUTPUT ? 4: 3;
                            selected <= 0;
                        end
                        3: if (MULTI_OUTPUT) begin
                            submenu <= 3;
                            selected <= 0;
                        end else if (ISEVISION_FB_OBSERVER) begin
                            submenu <= 6;
                            selected <= 0;
                        end else opened <= 0;
                        4: if (ISEVISION_FB_OBSERVER && MULTI_OUTPUT) begin
                            submenu <= 6;
                            selected <= 0;
                        end else opened <= 0;
                        default: opened <= 0;
                    endcase
                    1: case (selected)
                        0: integer_mode <= 0;
                        1: integer_mode <= 1;
                        2: pixel_width <= pixel_width + 1'b1;
                        3: begin
                            submenu <= 0;
                            selected <= 0;
                        end
                        4: opened <= 0;
                        default: selected <= 0;
                    endcase
                    2: case (selected)
                        0: diagnostics <= ~ diagnostics;
                        1: refresh_counter <= ~ refresh_counter;
                        2: counter_corner <= counter_corner + 1'b1;
                        3: diag_clear <= 1;
                        4: begin
                            submenu <= 0;
                            selected <= 1 + (BLOOM_CONTROL ? 1: 0);
                        end
                        5: opened <= 0;
                        default: selected <= 0;
                    endcase
                    3: case (selected)
                        0: if (! settings_busy) load_request <= 1;
                        1: if (! settings_busy) save_request <= 1;
                        2: if (BLOOM_CONTROL) begin
                            submenu <= 0;
                            selected <= (MULTI_OUTPUT ? 3: 2) + 1;
                        end else logo_enabled <= ~ logo_enabled;
                        3: if (BLOOM_CONTROL) opened <= 0;
                        else begin
                            submenu <= 0;
                            selected <= MULTI_OUTPUT ? 3: 2;
                        end
                        4: opened <= 0;
                    endcase
                    4: case (selected)
                        0, 1: if (output_720 != selected [0]) begin
                            output_720 <= selected [0];
                            submenu <= 5;
                            selected <= 0;
                            confirm_timer <= CONFIRM_CYCLES - 1;
                            countdown_bcd <= INITIAL_BCD;
                            second_timer <= FIRST_SECOND - 1;
                        end
                        2: begin
                            submenu <= 0;
                            selected <= 2 + (BLOOM_CONTROL ? 1: 0);
                        end
                        3: opened <= 0;
                    endcase
                    7: case (selected)
                        0: begin
                            logo_enabled <= ~ logo_enabled;
                            bloom_buffer_test <= 0;
                        end
                        1: bloom_strength <= bloom_strength + 1'b1;
                        2: bloom_threshold <= bloom_threshold + 1'b1;
                        3: begin
                            logo_enabled <= 0;
                            bloom_strength <= 1;
                            bloom_threshold <= 1;
                            bloom_buffer_test <= 0;
                        end
                        4: begin
                            submenu <= 0;
                            selected <= 1;
                        end
                        5: opened <= 0;
                    endcase
                    6: case (selected)
                        0: isevision_fb_debug <= ~ isevision_fb_debug;
                        1: if (! trace_busy) isevision_fb_clear <= 1;
                        2: if (! trace_busy) trace_request <= 1;
                        3: show_commands <= ~ show_commands;
                        4: begin
                            submenu <= 0;
                            selected <= (MULTI_OUTPUT ? 4: 3) + (BLOOM_CONTROL ? 1: 0);
                        end
                        5: opened <= 0;
                    endcase
                    5: begin
                        if (selected == 0) saved_720 <= output_720;
                        else output_720 <= saved_720;
                        submenu <= 4;
                        selected <= 0;
                    end
                    default: begin
                        submenu <= 0;
                        selected <= 0;
                    end
                endcase
            end
        end
    end
endmodule

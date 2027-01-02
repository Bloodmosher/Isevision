// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_effects_menu;
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0, short_press = 0, long_press = 0, apply_settings = 0;
    reg [13: 0] loaded_settings = 0;
    wire logo_enabled, bloom_buffer_test, opened, save_request, load_request;
    wire [1: 0] bloom_strength, bloom_threshold;
    wire [2: 0] submenu, selected;
    video_menu_control # (.BLOOM_ADJUST (1),.BLOOM_CONTROL (1),.MULTI_OUTPUT (1),.ISEVISION_FB_OBSERVER (1)) dut (
    .clk,.reset_n,.short_press,.long_press,.apply_settings,.loaded_settings,.trace_busy (1'b0),.settings_busy (1'b0),
    .bloom_strength,.bloom_threshold,.bloom_buffer_test,.logo_enabled,.submenu,.selected,.opened,.save_request,
    .load_request);

    task press (input bit lp);
        begin
            @ (negedge clk);
            long_press = lp;
            short_press = ! lp;
            @ (negedge clk);
            long_press = 0;
            short_press = 0;
            @ (negedge clk);
        end
    endtask
    integer saves = 0, loads = 0;

    always @ (posedge clk) begin
        if (save_request) saves <= saves + 1;
        if (load_request) loads <= loads + 1;
    end
    initial begin
        repeat (3) @ (negedge clk);
        reset_n = 1;
        repeat (3) @ (negedge clk);
        if (logo_enabled || bloom_strength != 1 || bloom_threshold != 1) $fatal (1, "defaults");
        press (0);
        press (0);
        press (1);
        if (submenu != 7 || logo_enabled) $fatal (1, "effects entry");
        press (1);
        if (! logo_enabled) $fatal (1, "enable");
        press (0);
        press (1);
        if (bloom_strength != 2) $fatal (1, "strength");
        repeat (3) press (1);
        if (bloom_strength != 1) $fatal (1, "strength wrap");
        press (0);
        press (1);
        if (bloom_threshold != 2) $fatal (1, "threshold");
        press (0);
        press (1);
        if (logo_enabled || bloom_strength != 1 || bloom_threshold != 1) $fatal (1, "reset");
        loaded_settings = 14'h3a00;
        apply_settings = 1;
        @ (negedge clk);
        apply_settings = 0;
        @ (negedge clk);
        if (! logo_enabled || bloom_strength != 2 || bloom_threshold != 3 || bloom_buffer_test) $fatal (1,
        "loaded effects");
        press (0);
        press (1);
        if (submenu != 0 || selected != 1) $fatal (1, "back");
        repeat (3) press (0);
        press (1);
        if (submenu != 3) $fatal (1, "load save entry");
        press (1);
        press (0);
        press (1);
        if (loads != 1 || saves != 1) $fatal (1, "load save pulses");
        press (0);
        press (1);
        press (0);
        press (1);
        if (submenu != 6) $fatal (1, "framebuffer debug entry");
        repeat (5) press (0);
        press (1);
        if (opened) $fatal (1, "exit");
        $display ("PASS EFFECTS MENU: defaults, adjustment wrap, reset, load/save, debug navigation");
        $finish;
    end
endmodule

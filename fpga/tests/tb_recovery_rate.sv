// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_recovery_rate;
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0, mode_locked = 0, observation_valid = 0, published = 0, selected = 0, output_available = 0;
    reg program_busy = 0, program_done = 0, program_fault = 0, diag_clear = 0;
    reg [3: 0] mode_flags = 0;
    reg [31: 0] field_ticks = 834600;
    wire program_start, run, range_fault;
    wire [39: 0] multiplier;
    wire [31: 0] average_ticks, selection_age, late_starts;
    video_rate_match # (.WINDOW_LOG2 (2)) dut (.*);

    always @ (posedge clk) program_done <= program_start;

    task ticks (input integer n); repeat (n) @ (negedge clk);
    endtask

    task configure; begin
            repeat (4) begin
                observation_valid = 1; ticks (1); observation_valid = 0; ticks (4);
            end
            ticks (100); if (! dut.configured) $fatal (1, "not configured");
        end
    endtask
    initial begin
        ticks (4); reset_n = 1; mode_locked = 1; ticks (2); configure ();
        published = 1; ticks (1); published = 0; ticks (420000);
        if (run) $fatal (1, "started without HDMI ready");
        output_available = 1; ticks (3);
        if (! run || late_starts != 1) $fatal (1, "missed midpoint not recovered");
        ticks (1000); if (late_starts != 1) $fatal (1, "count repeated while running");
        output_available = 0; ticks (3); if (run) $fatal (1, "lost output still running");
        output_available = 1; ticks (3); if (! run || late_starts != 2) $fatal (1, "HDMI reconnect stuck");
        program_fault = 1; ticks (3); if (run) $fatal (1, "fault not gated");
        program_fault = 0; ticks (3); if (! run || late_starts != 3) $fatal (1, "fault release stuck");
        mode_locked = 0; ticks (2); if (run || dut.publication_seen) $fatal (1, "mode loss kept stale frame");
        mode_locked = 1; ticks (2); configure (); ticks (420000);
        if (run) $fatal (1, "used publication from prior mode");
        // A fresh publication on the readiness edge must not use stale age.
        output_available = 0; published = 1; ticks (1); published = 0; ticks (420000);
        output_available = 1; published = 1; ticks (1); published = 0; ticks (100);
        if (run) $fatal (1, "fresh publication lost half-field delay");
        ticks (417210); if (! run) $fatal (1, "normal midpoint did not start");
        diag_clear = 1; ticks (1); diag_clear = 0; ticks (2);
        if (late_starts != 0 || ! run) $fatal (1, "diagnostic clear affected operation");
        $display ("RECOVERY RATE PASS: late HDMI, reconnect, faults, mode loss, fresh publication, clear"); $finish;
    end
    initial begin
        # 30000000; $fatal (1, "timeout");
    end
endmodule

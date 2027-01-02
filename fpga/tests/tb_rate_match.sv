// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_rate_match # (parameter WINDOW_LOG2 = 2);
    reg clk = 0;

    always # 10 clk = ~ clk;
    reg reset_n = 0, mode_locked = 0, observation_valid = 0, published = 0, selected = 0, output_available = 1;
    reg [3: 0] mode_flags = 0;
    reg [31: 0] field_ticks = 0;
    wire [31: 0] late_starts;
    wire diag_clear = 0;
    wire program_start, program_busy, program_done, program_fault, run, range_fault;
    wire [39: 0] multiplier;
    wire [31: 0] average_ticks, selection_age;
    wire mgmt_read, mgmt_write;
    wire [5: 0] mgmt_address;
    wire [31: 0] mgmt_writedata;
    reg [31: 0] mgmt_readdata = 0;
    wire mgmt_waitrequest;
    video_rate_match # (.WINDOW_LOG2 (WINDOW_LOG2)) dut (.*);
    video_pll_programmer # (.TIMEOUT_CYCLES (10000)) prog (.clk,.reset_n,.start (program_start),.multiplier,
    .busy (program_busy),.done (program_done),.fault (program_fault),.*);
    integer cycles = 0, mwrites = 0, kwrites = 0, starts = 0, remaining = 0, read_delay = 0;
    reg stall_forever = 0; reg [31: 0] saved_k = 0; reg [7: 0] saved_m = 9;
    // Variable bus stalls and delayed status responses, as in the vendor IP.
    assign mgmt_waitrequest = stall_forever || (cycles % 7 < 3) || (mgmt_read && read_delay < 2);

    always @ (posedge clk) begin
        cycles <= cycles + 1;
        if (mgmt_read) read_delay <= read_delay + 1; else read_delay <= 0;
        if (remaining > 0) remaining <= remaining - 1;
        mgmt_readdata <= remaining == 0 ? 1: 0;
        if (mgmt_write && ! mgmt_waitrequest) case (mgmt_address)
            0: if (mgmt_writedata != 1) $fatal (1, "not polling mode");
            4: begin
                mwrites <= mwrites + 1; saved_m <= mgmt_writedata [15: 8] + mgmt_writedata [7: 0];
                if (mgmt_writedata [16] || mgmt_writedata [17] != (mgmt_writedata [15: 8] != mgmt_writedata [7: 0])) $fatal (1, "bad M encoding");
            end
            7: begin
                kwrites <= kwrites + 1; saved_k <= mgmt_writedata;
            end
            2: begin
                remaining <= 55; starts <= starts + 1;
            end
            default: $fatal (1, "unexpected register");
        endcase
    end

    task field (input integer ticks); begin
            @ (negedge clk); field_ticks = ticks; observation_valid = 1;
            @ (negedge clk); observation_valid = 0; repeat (3) @ (negedge clk);
        end
    endtask

    task window (input integer a, input integer b); integer j; begin
            for (j = 0; j < (1 << (WINDOW_LOG2 - 1)); j = j + 1) begin
                field (a); field (b);
            end
        end
    endtask

    task settled; begin
            repeat (500) @ (negedge clk); if (program_busy || program_fault) $fatal (1, "program failed");
        end
    endtask

    task expected (input integer a, input integer b, input integer h); reg [63: 0] q; begin
            q = ((64 ' (h) * 1125 * 3 * 4) << 32) / (2 * 64 ' (a) + 2 * 64 ' (b));
            if (multiplier !== q [39: 0] || { saved_m, saved_k } !== q [39: 0]) $fatal (1, "rate mismatch got %h expected %h", multiplier, q);
        end
    endtask
    integer old_starts, old_mwrites;
    initial begin
        repeat (4) @ (negedge clk); reset_n = 1; mode_locked = 1;
        // NTSC progressive, deliberately different from nominal 59.94.
        window (834600, 834600); settled; expected (834600, 834600, 2200);
        if (run || ! dut.configured || mwrites != 1) $fatal (1, "startup sequencing");
        @ (negedge clk); published = 1; @ (negedge clk); published = 0;
        repeat (417302) @ (negedge clk); if (! run) $fatal (1, "mid-field startup failed");
        old_starts = starts; old_mwrites = mwrites;
        window (834600, 834600); settled; if (starts != old_starts) $fatal (1, "unnecessary reconfig");
        window (834620, 834620); settled; expected (834620, 834620, 2200);
        if (mwrites != old_mwrites || ! run) $fatal (1, "fine correction changed M or stopped raster");
        // Phase too close to a publication must slow output, without resetting it.
        @ (negedge clk); published = 1; @ (negedge clk); published = 0; selected = 1;
        @ (negedge clk); selected = 0;
        window (834620, 834620); settled;
        if (multiplier != (((64'd2200 * 1125 * 3 * 4) << 32) / (4 * 64'd834620)) - 750000 || ! run) $fatal (1, "phase guard sign");
        // Mode switch clears stale measurement and phase history.
        @ (negedge clk); mode_flags = 5; @ (negedge clk);
        if (run) $fatal (1, "mode switch not muted");
        // PAL lace alternating field durations: average both, not last field.
        window (997000, 1000200); settled; expected (997000, 1000200, 2640);
        if (average_ticks != 998600) $fatal (1, "field averaging");
        // Unsupported pixel rate rejected without touching PLL.
        old_starts = starts; window (700000, 700000); settled;
        if (! range_fault || starts != old_starts) $fatal (1, "range rejection");
        // Loss while an update is in flight must not authorize old output.
        window (999000, 999000); wait (program_busy); @ (negedge clk); mode_locked = 0;
        settled; if (run || dut.configured) $fatal (1, "stale completion accepted");
        @ (negedge clk); mode_flags = 2; mode_locked = 1; @ (negedge clk);
        window (833333, 833333); settled; expected (833333, 833333, 2200);
        @ (negedge clk); mode_flags = 10; @ (negedge clk);
        window (909091, 909091); settled; expected (909091, 909091, 2400);
        @ (negedge clk); mode_flags = 11; @ (negedge clk);
        window (908000, 910200); settled; expected (908000, 910200, 2400);
        @ (negedge clk); mode_flags = 14; @ (negedge clk);
        window (1000000, 1000000); settled; expected (1000000, 1000000, 2640);
        @ (negedge clk); mode_flags = 15; @ (negedge clk);
        window (999000, 1001000); settled; expected (999000, 1001000, 2640);
        @ (negedge clk); mode_flags = 11; @ (negedge clk);
        window (908000, 910200); settled; expected (908000, 910200, 2400);
        @ (negedge clk); mode_flags = 8; @ (negedge clk);
        window (1056400, 1056400); settled; expected (1056400, 1056400, 2800);
        @ (negedge clk); mode_flags = 9; @ (negedge clk);
        window (1055000, 1057780); settled; expected (1055000, 1057780, 2800);
        @ (negedge clk); mode_flags = 15; @ (negedge clk);
        window (1033004, 1036273); settled; expected (1033004, 1036273, 2640);
        @ (negedge clk); mode_flags = 14; @ (negedge clk);
        window (1025570, 1025570); settled; expected (1025570, 1025570, 2640);
        @ (negedge clk); mode_flags = 11; @ (negedge clk);
        window (908000, 910200); settled; expected (908000, 910200, 2400);
        @ (negedge clk); mode_flags = 12; @ (negedge clk);
        window (1440124, 1440124); settled; expected (1440124, 1440124, 3800);
        @ (negedge clk); mode_flags = 13; @ (negedge clk);
        window (1440124, 1442831); settled; expected (1440124, 1442831, 3800);
        @ (negedge clk); mode_flags = 11; @ (negedge clk);
        window (908000, 910200); settled; expected (908000, 910200, 2400);
        // Timeout is bounded and deasserts all bus requests.
        stall_forever = 1; window (909200, 909200);
        repeat (11000) @ (negedge clk);
        if (! program_fault || mgmt_read || mgmt_write || run) $fatal (1, "timeout handling");
        $display ("RATE MATCH TESTS PASSED: NTSC, PAL lace, Productivity, fine updates, phase, loss, stalls, timeout"); $finish;
    end
    initial begin
        # 30000000; $fatal (1, "test timeout");
    end
endmodule

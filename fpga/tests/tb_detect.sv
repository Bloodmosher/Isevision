// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_detect;
    reg clk = 0;

    always # 10 clk = ~ clk;
    reg reset_n = 0, c280_in = 0, cdac_in = 0, clock_run = 0, cdac_run = 0;
    real c280_half = 17.4603, cdac_half = 69.8415;

    always # (c280_half) if (clock_run) c280_in = ~ c280_in;

    always # (cdac_half) if (cdac_run) cdac_in = ~ cdac_in;
    wire ready, aga;
    universal_detect # (.WINDOW (5000),.SETTLE_WINDOWS (12),.C280_MIN (660),.C280_MAX (760),.CDAC_MIN (1300),
    .CDAC_MAX (1500)) dut (.*);

    task restart; begin
            reset_n = 0; # 500; reset_n = 1;
        end
    endtask

    task duration; begin
            # 1600000;
        end
    endtask
    initial begin
        restart (); duration (); if (ready) $fatal (1, "absent signals misclassified");
        cdac_run = 1; duration (); if (! ready || aga) $fatal (1, "NTSC legacy not detected");
        clock_run = 1; duration (); if (! ready || aga) $fatal (1, "live selection changed");
        restart (); duration (); if (! ready || ! aga) $fatal (1, "AGA not detected");
        clock_run = 0; cdac_run = 0; duration (); if (! ready || ! aga) $fatal (1, "clock loss switched machine");
        c280_half = 17.621; cdac_half = 70.4841; clock_run = 1; cdac_run = 1; restart (); duration (); if (! ready || ! aga) $fatal (1, "PAL AGA");
        clock_run = 0; restart (); duration (); if (! ready || aga) $fatal (1, "PAL legacy");
        clock_run = 1; c280_half = 71; restart (); duration (); if (! ready || aga) $fatal (1, "wrong clock accepted");
        clock_run = 0; cdac_run = 0; restart (); # 400000; clock_run = 1; c280_half = 17.4603; # 100000; clock_run = 0; # 1200000; if (ready) $fatal (1, "short burst accepted");
        clock_run = 1; duration (); if (! ready || ! aga) $fatal (1, "late stable clock not detected");
        $display ("DETECT PASS: absent, delayed, short burst, wrong frequency, PAL/NTSC, frozen selection"); $finish;
    end
    initial begin
        # 25000000; $fatal (1, "timeout");
    end
endmodule

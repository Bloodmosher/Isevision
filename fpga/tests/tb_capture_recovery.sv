// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_capture_recovery;
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0, enabled = 1, blank = 1, hsync_n = 1, vsync_n = 1, ready = 1;
    reg [23: 0] rgb = 0;
    wire [191: 0] packet;
    wire valid;
    wire [31: 0] rejected;
    amiga_capture_packets dut (.transparent (1'b0),.diag_clear (1'b0),.diag_status (),.clk,.reset_n,
    .enabled,.rgb,.blank,.hsync_n,.vsync_n,
    .mode_flags (3'b101),.packet,.valid,.ready,.rejected_fields (rejected));
    wire [31: 0] episodes, recoveries, streak;
    capture_recovery_monitor monitor (.clk,.reset_n,.clear (1'b0),.rejected_fields (rejected),.valid,
    .ready,.packet,.episodes,.recoveries,.streak);
    integer words = 0, ends = 0, bad_ends = 0, frames = 0;
    reg verify_pixels = 1;
    reg [191: 0] held;
    reg stalled = 0;

    always @ (posedge clk) if (reset_n) begin
        if (stalled && (! valid || packet !== held)) $fatal (1, "packet changed while stalled");
        stalled = valid && ! ready;
        held = packet;
        if (valid && ready) begin
            case (packet [191: 190])
                0: begin
                    frames = frames + 1;
                    words = 0;
                end
                1: begin
                    if (verify_pixels) begin
                        if (packet [185: 176] !== words / 2) $fatal (1, "row index");
                        if (packet [175: 167] !== (words % 2)) $fatal (1, "beat index");
                        if (words % 2 == 0) begin
                            if (packet [166: 151] !== 16'hffff || packet [127: 0] !== 128'h00000003000000020000000100000000)
                            $fatal (1, "full beat pixels");
                        end else if (packet [166: 151] !== 16'h00ff || packet [63: 0] !== 64'h0000000500000004)
                        $fatal (1, "partial beat pixels/mask");
                    end
                    words = words + 1;
                end
                2: begin
                    ends = ends + 1;
                    if (packet [186]) bad_ends = bad_ends + 1;
                    if (verify_pixels && (packet [186] || packet [31: 0] != 6 || packet [63: 32] != 3 || words != 6))
                    $fatal (1, "field geometry");
                end
            endcase
        end
    end

    task boundary;
        begin
            @ (negedge clk);
            blank = 1;
            vsync_n = 0;
            repeat (4) @ (negedge clk);
            vsync_n = 1;
            repeat (3) @ (negedge clk);
        end
    endtask

    task line (input integer n);
        integer i;
        begin
            for (i = 0; i < n; i = i + 1) begin
                @ (negedge clk);
                blank = 0;
                rgb = i;
            end
            @ (negedge clk);
            blank = 1;
            repeat (5) @ (negedge clk);
        end
    endtask
    initial begin
        repeat (3) @ (negedge clk);
        reset_n = 1;
        boundary ();
        line (6);
        line (6);
        line (6);
        boundary ();
        if (ends != 1) $fatal (1, "missing end");
        verify_pixels = 0;
        line (6);
        line (7);
        boundary ();
        if (bad_ends != 1) $fatal (1, "unequal widths accepted");
        ready = 0;
        line (12);
        ready = 1;
        repeat (4) @ (negedge clk);
        boundary ();
        if (bad_ends != 2 || rejected < 2) $fatal (1, "overflow field accepted");
        verify_pixels = 1;
        line (6);
        line (6);
        line (6);
        boundary ();
        if (ends != 4 || bad_ends != 2) $fatal (1, "failed to resynchronize");
        if (episodes != 1 || recoveries != 1 || streak != 0) $fatal (1, "first recovery counters %d %d %d",
        episodes, recoveries, streak);
        verify_pixels = 0;
        repeat (20) begin
            line (6);
            line (7);
            boundary ();
        end
        if (episodes != 2 || recoveries != 1 || streak != 20) $fatal (1, "continuous rejection counted as multiple episodes");
        verify_pixels = 1;
        line (6);
        line (6);
        line (6);
        boundary ();
        if (episodes != 2 || recoveries != 2 || streak != 0) $fatal (1, "long stretch did not recover");
        $display ("CAPTURE RECOVERY PASS: widths, FIFO congestion, 20 bad fields, clean recovery, packet stability");
        $finish;
    end
    initial begin
        # 1000000;
        $fatal (1, "timeout");
    end
endmodule

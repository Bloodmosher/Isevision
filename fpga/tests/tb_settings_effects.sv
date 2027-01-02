// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_settings_effects;
    wire startup_complete;

    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0;
    reg [31: 0] gpo = 0;
    reg load_request = 0, save_request = 0;
    reg [13: 0] settings = 14'h2bd5;
    wire [31: 0] gpi;
    wire busy;
    wire [3: 0] status;
    wire apply_settings;
    wire [13: 0] loaded_settings;
    video_settings_link # (.BLOOM_SETTINGS (1),.TIMEOUT_CYCLES (30),.AUTO_LOAD (0),.EXTENDED (1),.SPLASH_SETTINGS (1)) dut (.*);
    integer applies = 0;

    always @ (posedge clk) if (apply_settings) applies = applies + 1;

    task tick (input integer n); repeat (n) @ (negedge clk);
    endtask

    task request (input bit save); begin
            save_request = save; load_request = ! save; tick (1); save_request = 0; load_request = 0; tick (1);
        end
    endtask

    task reply (input [3: 0] result, input [13: 0] value); begin
            gpo = 32'h2d000d | ({ 18'd0, value [13: 9] } << 22) | ({ 31'd0, value [8] } << 17) | ({ 24'd0, value [7: 0] } << 8) | ({ 28'd0, result } << 4); tick (8);
            if (gpi [9: 8] != 0) $fatal (1, "request not released");
            gpo = 32'h2d0005; tick (4); if (busy) $fatal (1, "ack release");
        end
    endtask
    initial begin
        tick (3); reset_n = 1; tick (4); if (gpi != 32'h41344b56) $fatal (1, "boot signature");
        request (0); if (status != 7 || busy) $fatal (1, "no service");
        gpo = 5; tick (4); request (1); if (status != 7 || busy) $fatal (1, "old service must be rejected");
        gpo = 32'hd0005; tick (4); request (1); if (status != 7 || busy) $fatal (1, "v3 helper silently accepted effects");
        gpo = 32'h2d0005; tick (4); request (1);
        if (gpi != 32'ha44baed5 || ! busy) $fatal (1, "save request");
        settings = 0; request (0); if (gpi != 32'ha44baed5) $fatal (1, "busy request overwritten");
        reply (2, 8'hd5); if (status != 2 || applies) $fatal (1, "save applied settings");
        request (0); reply (4, 8'hff); if (status != 4 || applies) $fatal (1, "bad file applied");
        request (0); reply (2, 14'h3be3); if (applies != 1 || loaded_settings != 14'h3be3) $fatal (1, "load");
        request (1); tick (35); if (status != 8 || ! busy || gpi [9: 8] != 2) $fatal (1, "timeout released uncertain write");
        reply (5, 0); if (status != 5 || applies != 1) $fatal (1, "late result");
        $display ("EFFECTS SETTINGS HANDSHAKE PASSED"); $finish;
    end
    initial begin
        # 100000; $fatal (1, "timeout");
    end
endmodule

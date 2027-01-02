// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_frontend # (parameter PAL = 0, TRANSPARENT = 0);
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0, hs_in = 1, vs_in = 1, cdac_in = 0;

    always # (PAL ? 70.4841: 69.8415) cdac_in = ~ cdac_in;
    reg [11: 0] rgb_in = 12'hfa5;
    wire [191: 0] packet;
    wire valid;
    reg ready = 1;
    wire [351: 0] diagnostics;
    reg [2: 0] mode_flags = PAL ? 4: 0;
    legacy_frontend dut (.clk,.reset_n,.enabled (1'b1),.clear (1'b0),.mode_flags,.rgb_in,.pixelsw_in (TRANSPARENT != 0),
    .hs_in,.vs_in,.cdac_in,.packet,.valid,.ready,.diagnostics);
    integer good = 0, beats = 0, k, y, cycle = 0;
    localparam ROWS = PAL ? 288: 240, HT = PAL ? 6400: 6354;

    always @ (negedge clk) begin
        cycle = cycle + 1;
        ready = (cycle % 1000 >= 100);
    end

    always @ (posedge clk) if (reset_n && valid && ready) case (packet [191: 190])
        0: begin
            beats = 0;
            if (packet [189: 187] !== mode_flags) $fatal (1, "flags");
        end
        1: begin
            beats = beats + 1;
            if (packet [127: 0] !== { 4 { TRANSPARENT ? 32'h01ffaa55: 32'h00ffaa55 } }) $fatal (1, "RGB or transparency");
        end
        2: if (! packet [186]) begin
            if (packet [31: 0] != 1472 || packet [63: 32] != ROWS || beats != 368 * ROWS) $fatal (1, "geometry / backpressure %d",
            beats);
            good = good + 1;
        end
    endcase
    initial begin
        repeat (5) @ (negedge clk);
        reset_n = 1;
        for (k = 0; k < 4; k = k + 1) for (y = 0; y < (PAL ? 313: 263); y = y + 1) begin
            @ (negedge clk);
            hs_in = 0;
            vs_in = y >= 3;
            repeat (470) @ (negedge clk);
            hs_in = 1;
            repeat (HT - 471) @ (negedge clk);
        end
        if (good < 2) $fatal (1, "no complete fields");
        $display ("FRONTEND PASS PAL=%d complete=%d with DDR stalls", PAL, good);
        $finish;
    end
endmodule
// Behavioral model of the existing 1024-entry showahead FIFO, not a replacement RTL.

module capture_fifo (input wire reset_n, write_clk, read_clk, input wire [191: 0] write_data,
    input wire write_valid, output wire write_ready, output wire [191: 0] read_data, output wire read_valid,
    input wire read_ready);
    reg [191: 0] mem [0: 1023];
    reg [10: 0] wr = 0, rd = 0;
    assign write_ready = (wr - rd) != 1024;
    assign read_valid = wr != rd;
    assign read_data = mem [rd [9: 0]];

    always @ (posedge write_clk or negedge reset_n) if (! reset_n) wr <= 0;
    else if (write_valid && write_ready) begin
        mem [wr [9: 0]] <= write_data;
        wr <= wr + 1'b1;
    end

    always @ (posedge read_clk or negedge reset_n) if (! reset_n) rd <= 0;
    else if (read_valid && read_ready) rd <= rd + 1'b1;
endmodule

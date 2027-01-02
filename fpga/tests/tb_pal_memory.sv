// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_pal_memory;
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0;
    reg [191: 0] packet = 0;
    reg packet_valid = 0;
    wire packet_ready;
    reg request_valid = 0, request_frame = 0, request_bank = 0;
    reg [9: 0] request_row = 0;
    wire request_ready, request_done, frame_valid, line_write, line_valid, fault;
    wire [11: 0] frame_width;
    wire [10: 0] frame_height;
    wire [2: 0] frame_flags;
    wire [9: 0] line_address;
    wire [127: 0] line_data;
    wire cv, cw, cr, done, error, wv, wr, rv, rr;
    wire [31: 0] ca;
    wire [8: 0] cb;
    wire [127: 0] wd, rd;
    wire [15: 0] be;
    video_memory_rolling engine (.clk,.reset_n,.memory_ready (1'b1),
    .packet,.packet_valid,.packet_ready,.request_valid,.request_frame,.request_row,.request_bank,
    .request_ready,.request_done,.frame_valid,.frame_width,.frame_height,.frame_flags,
    .line_write,.line_address,.line_data,.line_valid,.fault,
    .cmd_valid (cv),.cmd_write (cw),.cmd_address (ca),.cmd_beats (cb),.cmd_ready (cr),.done,.error,
    .write_data (wd),.write_byteenable (be),.write_valid (wv),.write_ready (wr),
    .read_data (rd),.read_valid (rv),.read_ready (rr));
    wire [25: 0] aa;
    wire [8: 0] ab;
    wire [127: 0] aw;
    wire [15: 0] ae;
    wire ar, ax, waitreq;
    reg [127: 0] ad = 0;
    reg adv = 0;
    hps_memory_port # (.LIMIT (32'h33000000)) port (.clk,.reset_n,.memory_ready (1'b1),
    .cmd_valid (cv),.cmd_write (cw),.cmd_address (ca),.cmd_beats (cb),.cmd_ready (cr),.done,.error,
    .write_data (wd),.write_byteenable (be),.write_valid (wv),.write_ready (wr),
    .read_data (rd),.read_valid (rv),.read_ready (rr),.av_address (aa),.av_burstcount (ab),
    .av_writedata (aw),.av_byteenable (ae),.av_read (ar),.av_write (ax),
    .av_waitrequest (waitreq),.av_readdata (ad),.av_readdatavalid (adv));
    reg [127: 0] mem [0: 6143];
    integer cyc = 0, left = 0, ri = 0, j, idx, seen = 0, expected = 0;
    reg check_line = 0, expected_bank = 0;

    function integer index (input [25: 0] a);
        reg [25: 0] off;
        begin
            off = a - 26'h3000000;
            index = (off >> 19) * 1024 + ((off >> 9) & 511) * 2 + (off & 1);
        end
    endfunction
    assign waitreq = cyc % 5 == 1;

    always @ (posedge clk) begin
        cyc <= cyc + 1;
        adv <= 0;
        if (reset_n) begin
            if (ax && ! waitreq) begin
                idx = index (aa);
                if (idx < 0 || idx > 6143 || ab != 1) $fatal (1, "unexpected write geometry");
                for (j = 0; j < 16; j = j + 1) if (ae [j]) mem [idx] [j * 8 +: 8] <= aw [j * 8 +: 8];
            end
            if (ar && ! waitreq) begin
                left <= ab;
                ri <= index (aa);
            end
            if (left > 0 && cyc % 3 != 1) begin
                ad <= mem [ri];
                adv <= 1;
                ri <= ri + 1;
                left <= left - 1;
            end
            if (line_write) begin
                if (! check_line || line_address != { expected_bank, seen [8: 0] } || line_data !== expected + seen)
                $fatal (1, "line mismatch beat %d got %h expected %h row %d slots %d/%d", seen, line_data, expected + seen,
                request_row, engine.pool.display_even, engine.pool.display_odd);
                seen = seen + 1;
            end
        end
    end

    task send (input [191: 0] p);
        begin
            @ (negedge clk);
            packet = p;
            packet_valid = 1;
            while (! packet_ready) @ (negedge clk);
            @ (negedge clk);
            packet_valid = 0;
        end
    endtask
    reg [2: 0] mode = 5;
    reg phase_ok = 1;

    task begin_frame (input [15: 0] seq, input parity);
        reg [191: 0] p;
        begin
            p = 0;
            p [189: 187] = mode;
            p [149] = phase_ok;
            p [150] = parity;
            p [148: 133] = seq;
            send (p);
        end
    endtask

    task word (input integer row, input integer beat, input integer value);
        reg [191: 0] p;
        begin
            p = 0;
            p [191: 190] = 1;
            p [189: 187] = mode;
            p [185: 176] = row;
            p [175: 167] = beat;
            p [166: 151] = 16'hffff;
            p [127: 0] = value;
            send (p);
        end
    endtask

    task finish (input integer width, input integer height, input bad);
        reg [191: 0] p;
        begin
            p = 0;
            p [191: 190] = 2;
            p [189: 187] = mode;
            p [186] = bad;
            p [31: 0] = width;
            p [63: 32] = height;
            send (p);
        end
    endtask

    task request (input frame, input integer row, input bank);
        begin
            @ (negedge clk);
            request_valid = 1;
            request_frame = frame;
            request_row = row;
            request_bank = bank;
            while (! request_ready) @ (negedge clk);
            @ (negedge clk);
            request_valid = 0;
            while (! request_done) @ (negedge clk);
            @ (negedge clk);
        end
    endtask

    task field (input [15: 0] seq, input parity, input integer value);
        begin
            begin_frame (seq, parity);
            word (0, 0, value);
            word (0, 1, value + 1);
            word (1, 0, value + 100);
            word (1, 1, value + 101);
            finish (8, 2, 0);
            repeat (30) @ (negedge clk);
        end
    endtask

    task line (input integer row, input integer value);
        begin
            expected = value;
            seen = 0;
            expected_bank = row % 2;
            check_line = 1;
            request (0, row, row % 2);
            check_line = 0;
            if (! line_valid || seen != 2) $fatal (1, "rolling line not returned");
        end
    endtask

    task picture (input integer even_value, input integer odd_value);
        begin
            line (0, even_value);
            line (1, odd_value);
            line (2, even_value + 100);
            line (3, odd_value + 100);
        end
    endtask
    integer n;

    always @ (posedge clk) if (reset_n && ax && ! waitreq && engine.pool.display_valid) begin
        if (engine.cap_slot == engine.pool.display_even || engine.cap_slot == engine.pool.display_odd)
        $fatal (1, "capture overwrote a displayed field");
    end

    task tall_field (input integer seq, input parity, input integer value);
        integer row;
        begin
            begin_frame (seq, parity);
            for (row = 0; row < 288; row = row + 1) begin
                word (row, 0, value + row * 100);
                word (row, 1, value + row * 100 + 1);
            end
            finish (8, 288, 0);
            repeat (30) @ (negedge clk);
        end
    endtask
    initial begin
        repeat (3) @ (negedge clk);
        reset_n = 1;
        mode = 4;
        tall_field (0, 0, 1000);
        request (1, 0, 0);
        if (! frame_valid || frame_height != 288 || frame_flags != 4) $fatal (1, "PAL progressive descriptor");
        for (n = 0; n < 288; n = n + 1) line (n, 1000 + n * 100);
        mode = 5;
        tall_field (1, 0, 2000);
        tall_field (2, 1, 3000);
        request (1, 0, 0);
        if (! frame_valid || frame_height != 576 || frame_flags != 5) $fatal (1, "PAL weave descriptor");
        for (n = 0; n < 576; n = n + 1) line (n, (n % 2 ? 3000: 2000) + (n / 2) * 100);
        if (fault) $fatal (1, "memory fault");
        $display ("PAL MEMORY PASS: all 288 progressive rows and 576 woven rows read back, including row 255 boundary and bottom lines");
        $finish;
    end
    initial begin
        # 3000000;
        $fatal (1, "timeout");
    end
endmodule

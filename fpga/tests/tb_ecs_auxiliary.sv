// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_ecs_auxiliary # (parameter PALETTE = 0);
    localparam [19: 0] PRIMARY = PALETTE ? 20'h00255: 20'h00275;
    reg sample_ce = 0;
    integer sample_number = 0;
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg reset_n = 0, hs = 1, vs = 1;
    reg [23: 0] rgb = 0;
    wire cv;
    wire [19: 0] cw;
    reg inject = 0, injected_valid = 0;
    reg [19: 0] injected_word;
    wire control_valid = inject ? (injected_valid && sample_ce): cv;
    wire [19: 0] control_word = inject ? injected_word: cw;
    wire start, finish, good, byte_valid, fault, auxiliary_valid;
    wire [2: 0] kind;
    wire [19: 0] command;
    wire [8: 0] auxiliary_value;
    wire [31: 0] auxiliary_count;
    reg source_done = 0;
    integer pending = 0, controls = 0, raw_controls = 0, auxiliaries = 0;
    reg [19: 0] fixture [0: 342];
    integer pan;
    ecs_isevision_fb_live_control # (.ENABLE_GAME_CONTROL (1)) decoder (.sample_ce,.clk,.reset_n,.clear (1'b0),
    .hs,.vs,.rgb,
    .accepted_pulse (cv),.accepted_word (cw),.status ());
    ecs_isevision_fb_protocol_source # (.AUTO_HORIZONTAL (1)) dut (.sample_ce,.clk,.reset_n,.hs,.vs,
    .rgb,.control_valid,.control_word,
    .timing_verified (1'b0),.register_x (16'd0),.image_x (16'd0),.image_first_row (16'd7),
    .copro_first_row (16'd4),.image_rows (9'd234),.image_bytes (9'd368),.payload_byte_origin (9'd0),
    .start,.finish,.good,.kind,.command,.byte_valid,.row_base (),.row_bytes (),.data (),
    .ready (pending == 0),.source_done,.source_failed (1'b0),.source_fault (1'b0),.fault,
    .register_blocks (),.rejected (),.overruns (),.delivered (),.queued (),
    .auxiliary_valid,.auxiliary_value,.auxiliary_count);

    always @ (posedge clk) begin
        source_done <= 0;
        if (! reset_n) pending <= 0;
        else begin
            if (! inject) begin
                if (cv) raw_controls = raw_controls + 1;
                if (start) begin
                    if (kind != 2 && kind != 3) $fatal (1, "auxiliary scheduled payload");
                    if (kind == 2) begin
                        if (command !== PRIMARY) $fatal (1, "auxiliary replaced primary %h", command);
                        controls = controls + 1;
                    end
                end
                if (byte_valid) $fatal (1, "auxiliary emitted data");
                if (auxiliary_valid) begin
                    auxiliaries = auxiliaries + 1;
                    if (auxiliary_value !== 372 - pan) $fatal (1, "wrong raw auxiliary value");
                end
            end
            if (pending > 0) begin
                pending <= pending - 1;
                if (pending == 1) source_done <= 1;
            end
            if (start) pending <= 5;
        end
    end

    task tick;
        begin
            sample_ce = 1;
            @ (posedge clk);
            # 1;
            @ (negedge clk);
            sample_ce = 0;
            // Alternating three/four clock pixel spacing, including deliberately longer gaps.
            repeat (2 + (sample_number % 2) + (sample_number % 113 == 0 ? 3: 0)) begin
                @ (posedge clk);
                # 1;
                @ (negedge clk);
            end
            sample_number = sample_number + 1;
        end
    endtask

    task line_begin;
        begin
            hs = 0;
            rgb = 0;
            tick;
            hs = 1;
        end
    endtask

    task send_raw (input [19: 0] word);
        begin
            line_begin;
            repeat (320) tick;
            for (integer s = 0; s < 320; s = s + 1) begin
                rgb = s % 16 < 8 ? 24'h000011: 0;
                if (s % 16 == (word [19 - s / 16] ? 0: 13)) rgb = 24'h006677;
                repeat (4) tick;
            end
            rgb = 0;
            repeat (200) tick;
        end
    endtask

    task pulse (input [19: 0] word);
        begin
            injected_word = word;
            injected_valid = 1;
            tick;
            injected_valid = 0;
            tick;
        end
    endtask

    task negative (input [19: 0] primary, input integer row, input [19: 0] candidate, input bit new_frame);
        begin
            reset_n = 0;
            repeat (3) tick;
            reset_n = 1;
            tick;
            pulse (primary);
            repeat (row) begin
                line_begin;
                repeat (3) tick;
            end
            if (new_frame) begin
                vs = 0;
                tick;
                vs = 1;
                tick;
            end
            injected_word = candidate;
            injected_valid = 1;
            sample_ce = 1;
            # 1;
            if (! dut.primary_valid || dut.auxiliary_match) $fatal (1, "overbroad auxiliary match");
            tick;
            injected_valid = 0;
            tick;
        end
    endtask
    initial begin
        $readmemh ("tests/fixtures/isevision_fb_pan_strip_audit/auxiliary_words.hex", fixture);
        repeat (3) tick;
        reset_n = 1;
        for (pan = 7; pan <= 349; pan = pan + 1) begin
            vs = 0;
            tick;
            vs = 1;
            tick;
            send_raw (PRIMARY);
            repeat (PALETTE ? 3: 2) begin
                line_begin;
                repeat (1800) tick;
            end
            send_raw (fixture [pan - 7]);
            repeat (30) tick;
            if (fault || controls != pan - 6 || auxiliaries != pan - 6 || raw_controls != 2 * (pan - 6))
            $fatal (1, "routing pan=%d fault=%b controls=%d auxiliary=%d raw=%d", pan, fault, controls, auxiliaries,
            raw_controls);
            if (dut.framing.command !== PRIMARY || dut.primary_word !== PRIMARY)
            $fatal (1, "primary state changed");
        end
        inject = 1;
        negative (20'h275, 2, 20'h04b65, 0);
        negative (20'h275, 4, 20'h04b65, 0);
        negative (20'h255, 3, 20'h04b65, 0);
        negative (20'h255, 5, 20'h04b65, 0);
        negative (20'h255, 4, 20'h84b65, 0);
        negative (20'h255, 4, 20'h04b65, 1);
        negative (20'h1275, 3, 20'h04b65, 0);
        negative (20'h275, 3, 20'h84b65, 0);
        negative (20'h275, 3, 20'h04b65, 1);
        $display ("ISEVISION_FB AUXILIARY ROUTING PASS: 343 original sender words through raw decoder, primary retained, no auxiliary DDR command/data, wrong slot/header/context rejected");
        $finish;
    end
    initial begin
        # 150000000;
        $fatal (1, "timeout");
    end
endmodule

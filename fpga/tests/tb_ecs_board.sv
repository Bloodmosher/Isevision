// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

`timescale 1ns/1ps

module tb_ecs_board # (parameter AUTO_HORIZONTAL = 0, CONCURRENT = 0, OUTPUT720 = 0, REAL_TAIL = 0,
    PAD_TAIL = 0);
    reg clk = 0;

    always # 5 clk = ~ clk;
    reg sample_ce = 0;
    integer sample_number = 0;
    reg reset_n = 0, hs = 1, vs = 1, arm = 0;
    reg [23: 0] rgb = 0;
    wire start, byte_valid, finish, good, fault;
    wire [2: 0] kind;
    wire [19: 0] command;
    wire [16: 0] row_base;
    wire [7: 0] data;
    wire [31: 0] register_blocks, delivered, rejected, overruns;
    wire [4: 0] queued;
    wire ready, source_done, source_failed, bridge_fault;
    reg [8: 0] width = 368;
    wire [8: 0] row_bytes;
    wire cv;
    wire [19: 0] cw;
    reg synthetic = 0, synthetic_cv = 0;
    reg [19: 0] synthetic_word = 20'h01255;
    reg [15: 0] image_x = 285, first_row = 7;
    wire selected_cv = synthetic ? (synthetic_cv && sample_ce): cv;
    wire [19: 0] selected_word = synthetic ? synthetic_word: cw;
    reg [7: 0] palette [0: 770];
    reg [23: 0] image_palette [0: 15];
    wire [16: 0] expected_base = synthetic ? 17'd4824: 17'd743;
    wire [19: 0] expected_command = synthetic ? synthetic_word: 20'h1275;
    wire [9: 0] register_length = synthetic ? 10'd771: 10'd294;
    ecs_isevision_fb_live_control # (.ENABLE_GAME_CONTROL (1)) control_i (.sample_ce,.clk,.reset_n,.clear (1'b0),
    .hs,.vs,.rgb,
    .accepted_pulse (cv),.accepted_word (cw),.status ());
    ecs_isevision_fb_protocol_source # (.AUTO_HORIZONTAL (AUTO_HORIZONTAL),.PAD_IMAGE_TAIL (PAD_TAIL)) dut (.sample_ce,
    .clk,.reset_n,.hs,.vs,.rgb,.control_valid (selected_cv),.control_word (selected_word),
    .timing_verified (1'b1),.register_x (16'd337),.image_x,.image_first_row (first_row),
    .copro_first_row (16'd4),.image_rows (9'd236),.image_bytes (width),.payload_byte_origin (9'd0),
    .start,.kind,.command,.row_base,.row_bytes,.ready,.byte_valid,.data,.finish,.good,
    .source_done,.source_failed,.source_fault (bridge_fault),.fault,.register_blocks,.queued,.delivered,
    .rejected,.overruns);
    reg [26: 0] samples [0: 14551], image_samples [0: 1818];
    reg [7: 0] expected [0: 293], image_expected [0: 367];
    integer reg_packets = 0, image_packets = 0, begins = 0, byte_count = 0;
    reg image_packet = 0;

    always @ (posedge clk) begin
        if (reset_n) begin
            if (source_failed || bridge_fault) $fatal (1, "integrated capture/DDR failure");
            if (start) begin

                if (kind >= 2) begin
                    if (kind != 2 && kind != 3) $fatal (1, "unexpected publication");

                end else begin
                    image_packet = kind == 0;
                    byte_count = 0;
                    if (image_packet) begin
                        image_packets = image_packets + 1;
                        if (row_bytes !== width) $fatal (1, "runtime width lost");
                        // Candidate model only: address load -370 + three blank-line strides.
                        if (row_base !== 17 ' (743 + ((image_packets - 1) % 236) * 371)) $fatal (1, "candidate native address %h",
                        row_base);
                    end else reg_packets = reg_packets + 1;
                    if (command !== expected_command) $fatal (1, "wrong packet command");
                end
            end
            if (byte_valid && image_packet) begin
                for (integer bitno = 0; bitno < 6; bitno = bitno + 1) if (command [12 + bitno])
                expected_memory [((bitno % 2) * 6 + bitno / 2 + (command [8] ? 3: 0)) * 131072 + ((row_base + byte_count) % 131072)] = data;
            end
            if (byte_valid) begin
                if (byte_count >= (image_packet ? width: register_length) || data !== (image_packet ? ((REAL_TAIL && ((image_packets - 1) % 236) >= 234) ? 8'd0: image_expected [byte_count]): (synthetic ? palette [byte_count]: expected [byte_count]))) $fatal (1,
                "native input byte mismatch");
                byte_count = byte_count + 1;
            end
            if (finish) begin
                if (! good || byte_count != (image_packet ? width: register_length)) $fatal (1, "bad packet end");
            end
        end
    end
    wire mem_clk = clk;
    reg pixel_clk = 0;

    always # (OUTPUT720 ? 6.408: 3.204) pixel_clk = ~ pixel_clk;
    wire o_valid, o_write, o_ready, o_done, o_error, o_wvalid, o_wready, o_rvalid, o_rready;
    wire [31: 0] o_address;
    wire [8: 0] o_beats;
    wire [127: 0] o_wdata, o_rdata;
    wire [15: 0] o_mask;
    wire memory_fault;
    reg [11: 0] px = 0, py = 0;
    wire pf = px == 0 && py == 0;
    wire [10: 0] sy = 11 ' (py / (OUTPUT720 ? 3: 4));
    integer overlapping_reads = 0;

    always @ (posedge pixel_clk) if (! reset_n) begin
        px <= 0;
        py <= CONCURRENT ? 300: 0;
    end else if (px == (OUTPUT720 ? 1649: 2199)) begin
        px <= 0;
        py <= py == (OUTPUT720 ? 749: 1124) ? 0: py + 1'b1;
    end else px <= px + 1'b1;

    always @ (posedge mem_clk) if (reset_n && CONCURRENT && pipeline.engine.reading && pipeline.engine.rcv && pipeline.engine.rcr && dut.queue_i.collecting) overlapping_reads <= overlapping_reads + 1;
    isevision_fb_protocol_pipeline # (.ECS_INPUT (1),.SNAPSHOT_DISPLAY (1),.SUPPORT_PANORAMA (1),.CAPTURE_FAST_READ (1),
    .CAPTURE_RELEASE_AFTER_COPY (1)) pipeline (.display_panorama_compatibility (1'b0),
    .row_bytes,.display_pairs (9'd368),.display_rows (9'd236),.display_first_copro (9'd2),.display_left_pairs (9'd1),
    .reset_n,.capture_clk (clk),.memory_clk (mem_clk),.pixel_clk,.start (1'b0),.kind (3'd0),.command (20'd0),
    .row_base (17'd0),.ready (),.byte_valid (1'b0),.data (8'd0),.finish (1'b0),.good (1'b0),
    .ecs_selected (1'b1),.ecs_start (start),.ecs_kind (kind),.ecs_command (command),.ecs_base (row_base),
    .ecs_ready (ready),.ecs_byte_valid (byte_valid),.ecs_data (data),.ecs_finish (finish),.ecs_good (good),
    .ecs_fault (bridge_fault),.ecs_done (source_done),.ecs_failed (source_failed),
    .source_fault (),.source_done (),.source_failed (),.rejected (),.memory_ready (1'b1),.memory_initialized (1'b1),
    .source_x (px [10: 0]),.source_y (sy),.isevision_fb_origin_x (11'd0),.isevision_fb_origin_y (11'd0),
    .source_visible (CONCURRENT != 0),.isevision_fb_geometry_valid (CONCURRENT != 0),.hide_commands (1'b0),
    .native_left (24'd0),.native_right (24'd0),.native_weight (8'd0),.native_valid (CONCURRENT != 0),
    .frame_start (CONCURRENT && pf),.output_720 (OUTPUT720 != 0),.raw_de (CONCURRENT && px < (OUTPUT720 ? 1280: 1920) && py < (OUTPUT720 ? 720: 1080)),
    .x (px),.y (py),.rgb (),.mask (),.underruns (),.fault (memory_fault),.generation (),
    .cmd_valid (o_valid),.cmd_write (o_write),.cmd_address (o_address),.cmd_beats (o_beats),.cmd_ready (o_ready),
    .done (o_done),.error (o_error),
    .write_data (o_wdata),.write_byteenable (o_mask),.write_valid (o_wvalid),.write_ready (o_wready),
    .read_data (o_rdata),.read_valid (o_rvalid),.read_ready (o_rready));
    reg [7: 0] memory [0: 1572863], expected_memory [0: 1572863];
    integer cycle = 0, writes = 0, checked = 0, failures = 0;

    function automatic [7: 0] value (input integer component, input integer bank, input integer offset);
        begin
            case (component) 0: value = offset % 256;
                1: value = (offset / 256) % 256;
                2: value = bank ? 8'hc0: 8'h40;
            endcase
        end
    endfunction
    reg vbusy = 0;

    always @ (posedge mem_clk) if (! reset_n) vbusy <= 0;
    else begin
        if (c_ready [0]) vbusy <= 1;
        if (c_done [0]) vbusy <= 0;
    end
    wire cmd_valid, cmd_write, cmd_ready, done, error, master_write_valid, master_write_ready, read_valid, read_ready;
    wire [31: 0] cmd_address;
    wire [8: 0] cmd_beats;
    wire [127: 0] master_write_data, read_data;
    wire [15: 0] master_mask;
    wire [1: 0] c_ready, c_done, c_error, c_wready, c_rvalid;
    wire [255: 0] c_rdata;
    assign o_ready = c_ready [1];
    assign o_done = c_done [1];
    assign o_error = c_error [1];
    assign o_wready = c_wready [1];
    assign o_rvalid = c_rvalid [1];
    assign o_rdata = c_rdata [255: 128];
    isevision_fb_ddr_arbiter arbiter (.clk (mem_clk),.reset_n,.c_valid ({ o_valid, ! vbusy }),.c_write ({ o_write, 1'b0 }),
    .c_address ({ o_address, 32'h30000000 }),.c_beats ({ o_beats, 9'd16 }),
    .c_wdata ({ o_wdata, 128'd0 }),.c_mask ({ o_mask, 16'd0 }),.c_wvalid ({ o_wvalid, 1'b0 }),.c_ready,
    .c_done,.c_error,.c_wready,.c_rvalid,.c_rdata,.c_rready ({ o_rready, 1'b1 }),
    .cmd_valid,.cmd_write,.cmd_address,.cmd_beats,.cmd_ready,.done,.error,.write_data (master_write_data),
    .write_byteenable (master_mask),
    .write_valid (master_write_valid),.write_ready (master_write_ready),.read_data,.read_valid,.read_ready,
    .video_commands (),.isevision_fb_commands (),.rejected_commands ());
    wire [25: 0] av_address;
    wire [8: 0] av_burstcount;
    wire [127: 0] av_writedata;
    reg [127: 0] av_readdata = 0;
    wire [15: 0] av_byteenable;
    wire av_read, av_write;
    wire av_waitrequest = cycle % 7 < 3;
    reg av_readdatavalid = 0;
    reg force_corrupt = 0;
    integer remaining = 0, read_addr = 0;
    hps_memory_port # (.LIMIT (32'h33180000)) memory_port (.clk (mem_clk),.reset_n,.memory_ready (1'b1),
    .cmd_valid,.cmd_write,.cmd_address,.cmd_beats,.cmd_ready,.done,.error,
    .write_data (master_write_data),.write_byteenable (master_mask),.write_valid (master_write_valid),
    .write_ready (master_write_ready),.read_data,.read_valid,.read_ready,
    .av_address,.av_burstcount,.av_writedata,.av_byteenable,.av_read,.av_write,.av_waitrequest,.av_readdata,
    .av_readdatavalid);
    integer addr;

    always @ (negedge mem_clk) cycle = cycle + 1;

    always @ (posedge mem_clk) begin
        av_readdatavalid <= 0;
        if (reset_n) begin
            if (remaining > 0 && cycle % 5 != 1) begin
                av_readdatavalid <= 1;
                for (integer lane = 0; lane < 16; lane = lane + 1) av_readdata [lane * 8 +: 8] <= (read_addr >= 0 ? memory [read_addr + lane]: 8'd0) ^ (force_corrupt ? 8'hff: 8'd0);
                remaining = remaining - 1;
                read_addr = read_addr + 16;
            end
            if ((av_write || av_read) && ! av_waitrequest) begin
                if (av_address != 26'h3000000 && (av_address < 26'h3300000 || av_address >= 26'h3318000)) $fatal (1,
                "escaped aperture");
                addr = (av_address - 26'h3300000) * 16;
                if (av_write) begin
                    writes = writes + 1;
                    for (integer lane = 0; lane < 16; lane = lane + 1) if (av_byteenable [lane]) memory [addr + lane] = av_writedata [lane * 8 +: 8];
                end else begin
                    remaining = av_burstcount;
                    read_addr = av_address == 26'h3000000 ? - 100000: addr;
                end
            end
        end
    end

    task tick;
        begin
            sample_ce = 1;
            @ (posedge clk);
            # 1;
            @ (negedge clk);
            sample_ce = 0;
            repeat (2 + (sample_number % 2)) begin
                @ (posedge clk);
                # 1;
                @ (negedge clk);
            end
            sample_number = sample_number + 1;
        end
    endtask

    task replay;
        begin
            vs = 0;
            tick;
            vs = 1;
            tick;
            for (integer row = 0; row < 8; row = row + 1) begin
                hs = 0;
                rgb = 0;
                tick;
                for (integer x = 0; x < 1819; x = x + 1) begin
                    hs = samples [row * 1819 + x] [24];
                    vs = samples [row * 1819 + x] [25];
                    rgb = samples [row * 1819 + x] [23: 0];
                    tick;
                end
            end
            hs = 0;
            rgb = 0;
            tick;
            hs = 1;
            repeat (1819) tick;
            hs = 0;
            tick;
            for (integer image_row = 0; image_row < 236; image_row = image_row + 1) begin
                if (image_row != 0) begin
                    hs = 0;
                    rgb = 0;
                    tick;
                end
                for (integer x = 0; x < 1819; x = x + 1) begin
                    hs = image_samples [x] [24];
                    vs = image_samples [x] [25];
                    rgb = image_samples [x] [23: 0];
                    if (REAL_TAIL && image_row == 234 && x >= 268 && x <= 1780) rgb = 24'h888899;
                    if (REAL_TAIL && image_row == 235) rgb = 0;
                    tick;
                end
            end
            rgb = 0;
            repeat (1600) tick;
        end
    endtask

    function [23: 0] reg_rgb (input [3: 0] n);
        reg [11: 0] v;
        begin
            case (n)
                0: v = 'h000;
                1: v = 'h067;
                2: v = 'h06e;
                3: v = 'h06f;
                4: v = 'h0f6;
                5: v = 'h0f7;
                6: v = 'h0fe;
                7: v = 'h0ff;
                8: v = 'hf00;
                9: v = 'hf67;
                10: v = 'hf6e;
                11: v = 'hf6f;
                12: v = 'hff6;
                13: v = 'hff7;
                14: v = 'hffe;
                15: v = 'hfff;
            endcase
            reg_rgb = { v [11: 8], v [11: 8], v [7: 4], v [7: 4], v [3: 0], v [3: 0] };
        end
    endfunction

    task synthetic_field;
        integer idx, sym, span;
        reg [3: 0] nib;
        begin
            synthetic = 1;
            width = 320;
            image_x = 409;
            first_row = 18;
            vs = 0;
            rgb = 0;
            tick;
            vs = 1;
            tick;
            synthetic_cv = 1;
            tick;
            synthetic_cv = 0;
            tick;
            idx = 0;
            for (integer line_no = 1; line_no <= 18; line_no = line_no + 1) begin
                hs = 0;
                rgb = 0;
                tick;
                hs = 1;
                for (integer x = 0; x < 1819; x = x + 1) begin
                    rgb = 0;
                    span = line_no == 3 ? 1296: 1408;
                    if (line_no <= 3 && x >= 337 && x < 337 + span) begin
                        sym = (x - 337) / 2;
                        if (sym % 8 < 2) nib = 15;
                        else if (sym % 2 == 0) nib = palette [idx] [7: 4];
                        else nib = palette [idx] [3: 0];
                        rgb = reg_rgb (nib);
                        if ((x - 337) % 2 == 1 && sym % 8 >= 3 && sym % 2 == 1) idx = idx + 1;
                    end
                    if (line_no == 18 && x >= 409 && x < 409 + 1280) begin
                        sym = (x - 409) / 2;
                        rgb = image_palette [sym % 2 == 0 ? image_expected [sym / 2] [7: 4]: image_expected [sym / 2] [3: 0]];
                    end
                    tick;
                end
            end
            rgb = 0;
            repeat (2000) tick;
        end
    endtask
    initial begin
        for (integer a = 0; a < 1572864; a = a + 1) begin
            memory [a] = 0;
            expected_memory [a] = 0;
        end
        $readmemh ("tests/fixtures/karate_auto_trigger_20261222/raw_rows.hex", samples);
        $readmemh ("tests/fixtures/karate_auto_trigger_20261222/register_expected.hex", expected);
        $readmemh ("tests/fixtures/karate_image_trace_20261222/raw_row.hex", image_samples);
        $readmemh ("tests/fixtures/karate_image_trace_20261222/expected.hex", image_expected);
        $readmemh ("tests/fixtures/ovfit640/palette.hex", palette);
        $readmemh ("tests/fixtures/isevision_fb_karate/game_palette.hex", image_palette);
        repeat (4) tick;
        reset_n = 1;
        arm = 1;
        tick;
        arm = 0;
        repeat (4) tick;
        repeat (CONCURRENT ? 3: 1) replay;
        repeat (10000) tick;
        if (REAL_TAIL && PAD_TAIL == 0) begin
            $display ("Tail evidence: first=%h command=%h position=%h detail=%h reason=%h", dut.diagnostics [63: 32],
            dut.diagnostics [95: 64], dut.diagnostics [127: 96], dut.diagnostics [255: 192], dut.diagnostics [159: 128]);
            if (! fault || memory_fault || dut.diagnostics [63: 32] != 32'h20 || dut.diagnostics [95: 64] != 32'h1275 || dut.diagnostics [127: 112] != 242 || dut.diagnostics [255: 192] != 64'h48000032) $fatal (1,
            "tail did not reproduce hardware evidence");
            $display ("ISEVISION_FB NTSC TAIL REPRODUCED: queue first fault, row 242, black first symbol, exact rejection detail 48000032");
            $finish;
        end
        if (fault || memory_fault || reg_packets != (CONCURRENT ? 3: 1) || image_packets != (CONCURRENT ? 708: 236) || register_blocks != (CONCURRENT ? 3: 1) || queued != 0 || rejected || overruns)
        $fatal (1, "full board capture fault=%b native=%b address=%b packets=%d rejected=%d", fault, dut.native_fault,
        dut.address_fault, image_packets, rejected);
        for (integer a = 0; a < 1572864; a = a + 1) if (memory [a] !== expected_memory [a]) $fatal (1, "full aperture mismatch address=%h",
        a);
        if (PAD_TAIL != 0 && dut.receiver.accepted != (CONCURRENT ? 3: 1) * (237 - PAD_TAIL)) $fatal (1,
        "padding was counted as received artwork");
        $display ("Accepted wire packets=%0d (registers plus actual artwork only)", dut.receiver.accepted);
        if (CONCURRENT && overlapping_reads == 0) $fatal (1, "concurrent test did not overlap display reads with capture");
        $display ("Overlap reads=%0d auto=%0d concurrent=%0d", overlapping_reads, AUTO_HORIZONTAL, CONCURRENT);
        $display ("Checked image rows=%0d bytes=%0d", image_packets, image_packets * 368);
        $display ("ISEVISION_FB PROTOCOL BOARD CAPTURE PASS: %0d output rows, %0d bytes, full DDR aperture comparison under competing video reads",
        image_packets, image_packets * 368);
        $finish;
    end
    initial begin
        # 1000000000;
        $fatal (1, "timeout");
    end
endmodule

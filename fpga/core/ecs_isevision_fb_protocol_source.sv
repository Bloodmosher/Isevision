// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Sample-enabled ECS protocol decoding
//
// This is the ECS adaptation of the same raster protocol. Pixel positions and sample-age
// counters advance only on sample_ce; transaction handshakes still run on every 100 MHz clock.
// Confusing those two rates can duplicate symbols or miss acknowledgements. Row origins are
// acquired from the marker so board-specific HS phase does not move the payload window.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Common capture-side controller. No application ID, upload pass policy, or
// synthetic publish command. Feed its ordered output into the runtime bridge.
// Geometry is externally qualified, not inferred from COL or register contents.

module ecs_isevision_fb_protocol_source # (parameter AUTO_HORIZONTAL = 0, SYNC_SAMPLE_OFFSET = 17,
    PAD_IMAGE_TAIL = 0) (
    input wire sample_ce, clk, reset_n, hs, vs, input wire [23: 0] rgb,
    input wire control_valid, input wire [19: 0] control_word,
    input wire timing_verified, input wire [15: 0] register_x, image_x, image_first_row, copro_first_row,
    input wire [8: 0] image_rows, image_bytes, payload_byte_origin,
    output wire start, byte_valid, finish, good, output wire [2: 0] kind,
    output wire [19: 0] command, output wire [16: 0] row_base,
    output wire [8: 0] row_bytes, output wire [7: 0] data,
    input wire ready, source_done, source_failed, source_fault,
    output wire fault, output wire [31: 0] register_blocks, rejected, overruns, delivered,
    // Auxiliary value is diagnostic-only until its display semantics are qualified.
    output reg auxiliary_valid, output reg [8: 0] auxiliary_value,
    output reg [31: 0] auxiliary_count,
    output wire [255: 0] diagnostics,
    output wire [4: 0] queued
    );
    // Auxiliary control slot: after two CoPro rows or three palette rows, a 20-bit
    // waveform carries fixed header 04005 and nine variable bits [12:4]. It is
    // not a replacement component-write command. No FIELD semantics are inferred.
    reg control_old_hs, control_old_vs, have_primary;
    reg [15: 0] control_row;
    reg [19: 0] primary_word;
    wire control_hfall = sample_ce && control_old_hs && ! hs, control_vfall = sample_ce && control_old_vs && ! vs;
    wire auxiliary_match = control_valid && have_primary && ! control_hfall && ! control_vfall &&
    control_row == (primary_word [5] ? 16'd3: 16'd4) && primary_word [4] && primary_word [3: 0] == 5 &&
    primary_word [17: 12] == 0 && ! primary_word [18] && ! primary_word [11] &&
    (control_word & 20'hfe00f) == 20'h04005;
    wire primary_valid = control_valid && ! auxiliary_match;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            control_old_hs <= 1;
            control_old_vs <= 1;
            have_primary <= 0;
            control_row <= 0;
            primary_word <= 0;
            auxiliary_valid <= 0;
            auxiliary_value <= 0;
            auxiliary_count <= 0;
        end else begin
            if (sample_ce) begin
                control_old_hs <= hs;
                control_old_vs <= vs;
            end
            auxiliary_valid <= 0;
            if (control_hfall && have_primary && control_row != 65535) control_row <= control_row + 1'b1;
            if (primary_valid) begin
                have_primary <= 1;
                control_row <= 0;
                primary_word <= control_word;
            end
            if (auxiliary_match) begin
                auxiliary_valid <= 1;
                auxiliary_value <= control_word [12: 4];
                auxiliary_count <= auxiliary_count + 1'b1;
            end
            if (control_vfall) begin
                have_primary <= 0;
                control_row <= 0;
            end
        end
    end
    wire fs, ws, we, sv, fv, iw;
    wire [1: 0] rr;
    wire [8: 0] sampled_bytes;
    wire rs, rv, rf, rg, rready, rdone, rfailed, rx_fault;
    wire [2: 0] rk;
    wire [19: 0] rc;
    wire [16: 0] rb;
    wire [8: 0] rbytes;
    wire [7: 0] rd;
    wire [16: 0] native_base;
    wire native_valid, native_fault, queue_fault;
    // Explicit board-profile padding, never decoded or reported as received artwork.
    // The verified NTSC profile transmits 234 artwork rows in a 236-row layout.
    // Complete zero packets replace its absent tail, retaining command, native
    // address, queue ordering and the ordinary DDR write/fence path.
    wire ds, dv, df, dg;
    wire [2: 0] dk;
    wire [19: 0] dc;
    wire [16: 0] db;
    wire [8: 0] dbytes;
    wire [7: 0] dd;
    reg [2: 0] pad_state;
    reg [8: 0] pad_count, pad_bytes;
    reg [19: 0] pad_command;
    reg [16: 0] pad_base;
    reg pad_fault;
    wire pad_window = PAD_IMAGE_TAIL != 0 && iw && image_rows > PAD_IMAGE_TAIL &&
    control_row >= image_first_row + image_rows - PAD_IMAGE_TAIL;
    wire padding = pad_state != 0;
    assign rs = padding ? (pad_state == 1): ds;
    assign rv = padding ? (pad_state == 2): dv;
    assign rf = padding ? (pad_state == 3): df;
    assign rg = padding ? 1'b1: dg;
    assign rk = padding ? 3'd0: dk;
    assign rc = padding ? pad_command: dc;
    assign rb = padding ? pad_base: db;
    assign rbytes = padding ? pad_bytes: dbytes;
    assign rd = padding ? 8'd0: dd;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            pad_state <= 0;
            pad_count <= 0;
            pad_bytes <= 0;
            pad_command <= 0;
            pad_base <= 0;
            pad_fault <= 0;
        end
        else if (PAD_IMAGE_TAIL != 0) begin
            if (ws && pad_window) begin
                if (padding || ! rready || ! fv || ! native_valid || sampled_bytes == 0 || sampled_bytes > 384) pad_fault <= 1;
                else begin
                    pad_state <= 1;
                    pad_count <= 0;
                    pad_bytes <= sampled_bytes;
                    pad_command <= primary_word;
                    pad_base <= native_base;
                end
            end
            case (pad_state)
                1: pad_state <= 2;
                2: if (pad_count + 1'b1 == pad_bytes) pad_state <= 3;
                else pad_count <= pad_count + 1'b1;
                3: pad_state <= 4;
                4: if (rdone) begin
                    pad_state <= 0;
                    if (rfailed) pad_fault <= 1;
                end
            endcase
            if (padding && (fs || primary_valid)) pad_fault <= 1;
        end
    end

    reg address_fault, sync_mode_fault;
    wire sync_event;
    wire [31: 0] sync_misses;
    wire [63: 0] rejection_detail;
    wire [3: 0] receiver_reason;
    wire [31: 0] causes = { 24'd0, pad_fault, source_fault, queue_fault, rx_fault, native_fault, address_fault, (sync_misses != 0), sync_mode_fault };
    reg [31: 0] first_causes, first_command, first_position;
    reg [15: 0] diagnostic_x;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            first_causes <= 0;
            first_command <= 0;
            first_position <= 0;
            diagnostic_x <= 0;
        end
        else begin
            if (control_hfall) diagnostic_x <= 0;
            else if (sample_ce && diagnostic_x != 65535) diagnostic_x <= diagnostic_x + 1'b1;
            if (first_causes == 0 && causes != 0) begin
                first_causes <= causes;
                first_command <= { 12'd0, primary_word };
                first_position <= { control_row, diagnostic_x };
            end
        end
    end
    assign diagnostics = { rejection_detail, sync_misses, 28'd0, receiver_reason, first_position, first_command, first_causes, causes };
    ecs_isevision_fb_protocol_line_sync line_sync_i (.sample_ce,.clk,.reset_n,.hs,.vs,.rgb,.sync_event,
    .sync_x (),.acquired ());
    ecs_isevision_fb_protocol_framing # (.AUTO_HORIZONTAL (AUTO_HORIZONTAL),.PAD_IMAGE_TAIL (PAD_IMAGE_TAIL)) framing (
    .line_sync (sync_event),.sync_offset (16 ' (SYNC_SAMPLE_OFFSET)),.sync_misses,.sample_ce,.clk,.reset_n,
    .hs,.vs,.control_valid (primary_valid),.control_word,
    .timing_verified,.register_x,.image_x,.image_first_row,.image_rows,.image_bytes,
    .image_base (17'd0),.sampled_bytes,.frame_start (fs),.window_start (ws),.window_end (we),
    .symbol_valid (sv),.framing_verified (fv),.image_window (iw),.register_row (rr),
    .row_base (),.windows (),.short_windows ());
    isevision_fb_protocol_native_rows native_rows (.clk,.reset_n,.hs,.vs,.control_valid (primary_valid),
    .control_word,
    .timing_verified,.copro_first_row,.payload_byte_origin,
    .packet_start (rs),.packet_kind (rk),.packet_command (rc),.packet_byte_valid (rv),
    .packet_data (rd),.packet_finish (rf),.packet_good (rg),.row_base (native_base),
    .row_valid (native_valid),.fault (native_fault),.register_commit (),.register_blocks);

    always @ (posedge clk or negedge reset_n)
    if (! reset_n) begin
        address_fault <= 0;
        sync_mode_fault <= 0;
    end
    else begin
        if (AUTO_HORIZONTAL && primary_valid && ((| control_word [17: 12]) || control_word [4]) && ! control_word [6]) sync_mode_fault <= 1;
        if (ws && iw && fv && ! native_valid) address_fault <= 1;
    end
    isevision_fb_protocol_receiver receiver (.clk,.reset_n,.frame_start (fs),.control_valid (primary_valid),
    .control_word,
    .window_start (ws && ! pad_window),.window_end (we),.symbol_valid (sv),
    .framing_verified (fv && (! iw || native_valid)),.image_window (iw),.register_row (rr),
    .row_base (native_base),.rgb,.image_bytes (sampled_bytes),.out_bytes (dbytes),.busy (),
    .start (ds),.kind (dk),.command (dc),.out_base (db),.ready (rready),
    .byte_valid (dv),.data (dd),.finish (df),.good (dg),.source_done (rdone),.source_failed (rfailed),
    .fault (rx_fault),.accepted (),.rejected,.overruns,.rejection_detail,.last_reason (receiver_reason));
    assign fault = pad_fault || sync_mode_fault || sync_misses != 0 || address_fault || native_fault || rx_fault || queue_fault || source_fault;
    isevision_fb_protocol_event_queue queue_i (.clk,.reset_n,.frame_event (fs),.control_event (primary_valid),
    .control_word,
    .batch_event (1'b0),.batch_kind (3'd0),.batch_command (20'd0),.batch_base (17'd0),
    .payload_start (rs),.payload_kind (rk),.payload_command (rc),.payload_base (rb),
    .payload_row_bytes (rbytes),.payload_ready (rready),.payload_byte_valid (rv),.payload_data (rd),
    .payload_finish (rf),.payload_good (rg),.payload_done (rdone),.payload_failed (rfailed),
    .start,.kind,.command,.row_base,.row_bytes,.ready,.byte_valid,.data,.finish,.good,
    .source_done,.source_failed,.source_fault (source_fault || pad_fault || address_fault || native_fault || rx_fault || sync_mode_fault || (sync_misses != 0)),
    .fault (queue_fault),.queued,.delivered);
endmodule

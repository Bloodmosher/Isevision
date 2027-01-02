// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Isevision framebuffer integration
//
// Capture transactions cross into persistent memory ownership, then row requests and replies
// cross to the pixel domain. The optional ECS ingress supplies the same transaction contract as
// AGA, using its own bridge and acknowledgement routing. Only the selected frontend may advance
// a transaction. Display enable is synchronized and applied at a frame boundary so ordinary
// Workbench remains intact when the framebuffer is inactive.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Common CDC -> persistent memory -> shared-scaler display path.
// Capture row lengths and pixel-domain geometry cross in immutable mailboxes.

module isevision_fb_protocol_pipeline # (parameter ECS_INPUT = 0, COMPOSE_PIPELINE = 0, SNAPSHOT_DISPLAY = 0,
    CAPTURE_FAST_READ = 0, CAPTURE_RELEASE_AFTER_COPY = 0, SUPPORT_PANORAMA = 0) (
    input wire ecs_selected, ecs_start, ecs_byte_valid, ecs_finish, ecs_good,
    input wire [2: 0] ecs_kind, input wire [19: 0] ecs_command, input wire [16: 0] ecs_base, input wire [7: 0] ecs_data,
    output wire ecs_ready, ecs_done, ecs_failed, ecs_fault,
    input wire display_panorama_compatibility,
    input wire [8: 0] row_bytes,
    input wire [8: 0] display_pairs, display_rows, display_first_copro, display_left_pairs,
    input wire reset_n, capture_clk, memory_clk, pixel_clk,
    input wire start, input wire [2: 0] kind, input wire [19: 0] command, input wire [16: 0] row_base,
    output wire ready, input wire byte_valid, input wire [7: 0] data, input wire finish, good,
    output wire source_fault, source_done, source_failed, output wire [31: 0] rejected,
    input wire memory_ready, memory_initialized,
    input wire [10: 0] source_x, source_y, isevision_fb_origin_x, isevision_fb_origin_y,
    input wire source_visible, isevision_fb_geometry_valid, ecs_capture, hide_commands,
    input wire native_left_transparent, native_right_transparent,
    input wire [23: 0] native_left, native_right, input wire [7: 0] native_weight, input wire native_valid,
    input wire frame_start, output_720, raw_de, input wire [11: 0] x, y,
    output wire [23: 0] rgb, output wire mask, output wire requires_transparency, output wire [31: 0] underruns,
    output wire fault, output wire [31: 0] generation, output reg [31: 0] completed_lines, failed_lines,
    output wire cmd_valid, cmd_write, output wire [31: 0] cmd_address, output wire [8: 0] cmd_beats,
    input wire cmd_ready, done, error, output wire [127: 0] write_data, output wire [15: 0] write_byteenable,
    output wire write_valid, input wire write_ready, input wire [127: 0] read_data, input wire read_valid,
    output wire read_ready
    );
    wire mem_reset, pix_reset;
    reset_release mr (.clk (memory_clk),.async_reset_n (reset_n),.reset_n (mem_reset));
    reset_release pr (.clk (pixel_clk),.async_reset_n (reset_n),.reset_n (pix_reset));
    wire [9: 0] transaction_bytes;
    wire tv, tr, bv, br, te, tg, td, tf;
    wire [2: 0] tk;
    wire [19: 0] tc;
    wire [16: 0] tb;
    wire [7: 0] bd;
    // Both ingress bridges keep their own ownership state. Selection is frozen
    // for this reset lifetime; replies are gated back to the selected bridge.
    // No live clock mux is involved in this data-path selection.
    wire select_ecs = ECS_INPUT && ecs_selected;
    wire a_tv, a_bv, a_te, a_tg, e_tv, e_bv, e_te, e_tg;
    wire [2: 0] a_tk, e_tk;
    wire [19: 0] a_tc, e_tc;
    wire [16: 0] a_tb, e_tb;
    wire [7: 0] a_bd, e_bd;
    wire [9: 0] a_bytes, e_bytes;
    isevision_fb_protocol_capture_bridge # (.FAST_READ (CAPTURE_FAST_READ),.RELEASE_AFTER_COPY (CAPTURE_RELEASE_AFTER_COPY)) capture (.row_bytes,
    .transaction_bytes (a_bytes),.reset_n,.capture_clk,.memory_clk,.start,.kind,.command,.row_base,.ready,
    .byte_valid,.data,.finish,.good,.source_fault,.rejected,.source_done,.source_failed,
    .transaction_valid (a_tv),.transaction_ready (tr && ! select_ecs),.transaction_kind (a_tk),.transaction_command (a_tc),
    .transaction_base (a_tb),
    .out_byte_valid (a_bv),.out_byte_ready (br && ! select_ecs),.out_data (a_bd),.transaction_end (a_te),
    .transaction_good (a_tg),.transaction_done (td && ! select_ecs),.transaction_failed (tf && ! select_ecs));
    generate if (ECS_INPUT) begin: ecs_ingress
            isevision_fb_protocol_capture_bridge # (.FAST_READ (CAPTURE_FAST_READ),.RELEASE_AFTER_COPY (CAPTURE_RELEASE_AFTER_COPY)) bridge (
            .row_bytes,.transaction_bytes (e_bytes),.reset_n,.capture_clk (memory_clk),.memory_clk,
            .start (ecs_start),.kind (ecs_kind),.command (ecs_command),.row_base (ecs_base),.ready (ecs_ready),
            .byte_valid (ecs_byte_valid),.data (ecs_data),.finish (ecs_finish),.good (ecs_good),
            .source_fault (ecs_fault),.rejected (),.source_done (ecs_done),.source_failed (ecs_failed),
            .transaction_valid (e_tv),.transaction_ready (tr && select_ecs),.transaction_kind (e_tk),.transaction_command (e_tc),
            .transaction_base (e_tb),
            .out_byte_valid (e_bv),.out_byte_ready (br && select_ecs),.out_data (e_bd),.transaction_end (e_te),
            .transaction_good (e_tg),
            .transaction_done (td && select_ecs),.transaction_failed (tf && select_ecs));
        end else begin: no_ecs_ingress
            assign ecs_ready = 0;
            assign ecs_done = 0;
            assign ecs_failed = 0;
            assign ecs_fault = 0;
            assign e_bytes = 0;
            assign e_tv = 0;
            assign e_tk = 0;
            assign e_tc = 0;
            assign e_tb = 0;
            assign e_bv = 0;
            assign e_bd = 0;
            assign e_te = 0;
            assign e_tg = 0;
        end
    endgenerate
    // Multiplex the complete transaction bundle together. Metadata and byte
    // payload must always come from the same frontend as its finish/good flags.
    assign transaction_bytes = select_ecs ? e_bytes: a_bytes;
    assign tv = select_ecs ? e_tv: a_tv;
    assign tk = select_ecs ? e_tk: a_tk;
    assign tc = select_ecs ? e_tc: a_tc;
    assign tb = select_ecs ? e_tb: a_tb;
    assign bv = select_ecs ? e_bv: a_bv;
    assign bd = select_ecs ? e_bd: a_bd;
    assign te = select_ecs ? e_te: a_te;
    assign tg = select_ecs ? e_tg: a_tg;
    wire send, busy, completed, rv, rr, rd;
    wire [9: 0] request;
    wire [46: 0] mrequest;
    wire [10: 0] mreply;
    wire [43: 0] reply;
    localparam PIXEL_BITS = 26;
    wire lw, ls, lt, hires, enabled;
    wire [10: 0] la, ba;
    wire [23: 0] ld;
    wire [PIXEL_BITS - 1: 0] pixels;
    wire [PIXEL_BITS - 1: 0] write_pixels = { lt, ls, ld };
    wire engine_fault;
    wire ev, er, ebv, ebr, ee, eg, ed, ef, commit_fault, line_allow, engine_rr;
    wire [2: 0] ek;
    wire [19: 0] ec;
    wire [16: 0] eb;
    wire [7: 0] ebd;
    wire [9: 0] ebytes;
    generate if (SNAPSHOT_DISPLAY) begin: frame_commit
            isevision_fb_protocol_display_commit staging (.clk (memory_clk),.reset_n (mem_reset),
            .valid (tv),.ready (tr),.kind (tk),.command (tc),.base (tb),.bytes (transaction_bytes),
            .byte_valid (bv),.data (bd),.byte_ready (br),.ending (te),.good (tg),.completed (td),.failed (tf),
            .fault (commit_fault),
            .request_valid (rv),.request (mrequest [9: 0]),.line_allow,
            .out_valid (ev),.out_ready (er),.out_kind (ek),.out_command (ec),.out_base (eb),.out_bytes (ebytes),
            .out_byte_valid (ebv),.out_data (ebd),.out_byte_ready (ebr),.out_end (ee),.out_good (eg),.out_done (ed),
            .out_failed (ef));
        end else begin: direct_commit
            assign ev = tv;
            assign tr = er;
            assign ek = tk;
            assign ec = tc;
            assign eb = tb;
            assign ebytes = transaction_bytes;
            assign ebv = bv;
            assign ebd = bd;
            assign br = ebr;
            assign ee = te;
            assign eg = tg;
            assign td = ed;
            assign tf = ef;
            assign commit_fault = 0;
            assign line_allow = 1;
        end
    endgenerate
    assign rr = engine_rr && line_allow;
    assign fault = engine_fault || commit_fault;
    reg [8: 0] frame_pairs, frame_rows, frame_first, frame_left;
    reg [10: 0] frame_origin_x, frame_origin_y;
    reg frame_geometry_valid, frame_panorama;

    always @ (posedge pixel_clk or negedge pix_reset) begin
        if (! pix_reset) begin
            frame_panorama <= 0;
            frame_pairs <= 0;
            frame_rows <= 0;
            frame_first <= 0;
            frame_left <= 0;
            frame_origin_x <= 0;
            frame_origin_y <= 0;
            frame_geometry_valid <= 0;
        end
        else if (frame_start) begin
            frame_panorama <= SUPPORT_PANORAMA && display_panorama_compatibility;
            frame_pairs <= display_pairs;
            frame_rows <= display_rows;
            frame_first <= display_first_copro;
            frame_left <= display_left_pairs;
            frame_origin_x <= isevision_fb_origin_x;
            frame_origin_y <= isevision_fb_origin_y;
            frame_geometry_valid <= isevision_fb_geometry_valid && display_pairs > 0 && display_pairs <= 384 && display_rows > 0 &&
            { 1'b0, display_rows } + { 1'b0, display_first_copro } <= 290 && display_left_pairs <= 384;
        end
    end
    isevision_fb_protocol_memory # (.DEFER_AMIGA_SELECTION (1),.SUPPORT_PANORAMA (SUPPORT_PANORAMA)) engine (.clk (memory_clk),
    .reset_n (mem_reset),.memory_ready,.memory_initialized,
    .display_panorama_compatibility (mrequest [46]),.transaction_bytes (ebytes),.display_pairs (mrequest [45: 37]),
    .display_rows (mrequest [36: 28]),
    .display_first_copro (mrequest [27: 19]),.display_left_pairs (mrequest [18: 10]),
    .transaction_valid (ev),.transaction_ready (er),.transaction_kind (ek),.command (ec),.row_base (eb),
    .byte_valid (ebv),.data (ebd),.byte_ready (ebr),.transaction_end (ee),.transaction_good (eg),.transaction_done (ed),
    .transaction_failed (ef),
    .request_valid (rv && line_allow),.request (mrequest [9: 0]),.request_ready (engine_rr),.request_done (rd),
    .reply (mreply),
    .line_write (lw),.line_address (la),.line_data (ld),.line_selected (ls),.line_requires_transparency (lt),
    .line_hires (hires),.generation,.display_enabled (enabled),.fault (engine_fault),
    .cmd_valid,.cmd_write,.cmd_address,.cmd_beats,.cmd_ready,.done,.error,.write_data,.write_byteenable,
    .write_valid,.write_ready,.read_data,.read_valid,.read_ready);
    // Snapshot the generation when the line is accepted, not after a queued
    // register update could increment it during the mailbox acknowledgement.
    reg [31: 0] line_generation;

    always @ (posedge memory_clk or negedge mem_reset) begin
        if (! mem_reset) begin
            completed_lines <= 0;
            failed_lines <= 0;
        end
        else if (rd) begin
            if (mreply [10]) completed_lines <= completed_lines + 1'b1;
            else failed_lines <= failed_lines + 1'b1;
        end
    end

    always @ (posedge memory_clk) if (rv && rr) line_generation <= generation;
    cdc_mailbox # (.REQUEST_BITS (47),.REPLY_BITS (44)) mailbox (.reset_n,.source_clk (pixel_clk),.destination_clk (memory_clk),
    .send,.request ({ frame_panorama, frame_pairs, frame_rows, frame_first, frame_left, request }),.busy,
    .completed,.reply,.destination_valid (rv),.destination_ready (rr),.destination_request (mrequest),
    .destination_done (rd),.destination_reply ({ line_generation, hires, mreply }));
    wire overlay_mask;
    generate if (1) begin: shared_scaler
            wire [10: 0] other_address;
            wire [PIXEL_BITS - 1: 0] other_pixels;
            isevision_fb_game_line_buffer # (.PIXEL_BITS (PIXEL_BITS)) buffer (.mem_clk (memory_clk),.write_enable (lw),
            .write_address (la),.write_data (write_pixels),.pixel_clk,.read_address (ba),.read_data (pixels));
            isevision_fb_game_line_buffer # (.PIXEL_BITS (PIXEL_BITS)) adjacent (.mem_clk (memory_clk),.write_enable (lw),
            .write_address (la),.write_data (write_pixels),.pixel_clk,.read_address (other_address),.read_data (other_pixels));
            isevision_fb_protocol_scanout # (.COMPOSE_PIPELINE (COMPOSE_PIPELINE),.PIXEL_BITS (PIXEL_BITS)) scanout (.clk (pixel_clk),
            .reset_n (pix_reset),.frame_start,.raw_de,.x,
            .display_pairs (frame_pairs),.display_rows (frame_rows),.source_x,.source_y,
            .isevision_fb_origin_x (frame_origin_x),.isevision_fb_origin_y (frame_origin_y),.source_visible,
            .isevision_fb_geometry_valid (frame_geometry_valid),.ecs_capture,.hide_commands,
            .native_left_transparent,.native_right_transparent,.native_left,.native_right,.native_weight,.native_valid,
            .send,.request,.busy,.completed,.reply,.buffer_address (ba),.other_address,.buffer_data (pixels),
            .other_data (other_pixels),.rgb,.mask (overlay_mask),.underruns);
            assign requires_transparency = 0;
        end
    endgenerate
    // Only single-bit sticky failures cross here; payloads use the mailboxes.
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] fault_sync, source_fault_sync;

    always @ (posedge pixel_clk or negedge pix_reset) if (! pix_reset) begin
        fault_sync <= 0;
        source_fault_sync <= 0;
    end else begin
        fault_sync <= { fault_sync [1: 0], fault };
        source_fault_sync <= { source_fault_sync [1: 0], (source_fault || ecs_fault) };
    end
    // PIXELSW is a selection hint only while the Isevision framebuffer display is enabled.
    // Outside the Isevision framebuffer rectangle scanout deliberately blanks keyed margins;
    // without this gate ordinary Workbench color-zero pixels become black.
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] display_enable_sync;
    reg display_enable_frame;

    always @ (posedge pixel_clk or negedge pix_reset) begin
        if (! pix_reset) begin
            display_enable_sync <= 0;
            display_enable_frame <= 0;
        end
        else begin
            display_enable_sync <= { display_enable_sync [1: 0], enabled };
            if (frame_start) display_enable_frame <= display_enable_sync [2];
        end
    end
    assign mask = overlay_mask && display_enable_frame && ! fault_sync [2] && ! source_fault_sync [2];
endmodule

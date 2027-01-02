// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Persistent memory transaction owner
//
// Rows, register updates and controls are serialized with display fetches. A row becomes usable
// only after its write fence completes; acknowledging acceptance is not the same as
// acknowledging completion. Register and palette updates invalidate the relevant display
// generation so animated colors appear without re-uploading the image. Geometry is latched
// coherently with a request rather than sampled asynchronously during a DDR burst.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Persistent Isevision framebuffer memory owner. Kind 0 writes a complete runtime-sized row;
// kind 1 updates registers; kind 2 supplies control; kind 3 marks a source frame.
// Rows become visible after their DDR fence. There is no synthetic batch publish.
// Geometry inputs are memory-clock values, sampled on display row zero. The
// caller must transfer them coherently with that request, not cross them as wires.

module isevision_fb_protocol_memory # (parameter DEFER_AMIGA_SELECTION = 0, SUPPORT_PANORAMA = 0) (
    input wire display_panorama_compatibility,
    input wire [9: 0] transaction_bytes,
    input wire [8: 0] display_pairs, display_rows, display_first_copro, display_left_pairs,
    input wire clk, reset_n, memory_ready, memory_initialized,
    input wire transaction_valid, output wire transaction_ready,
    input wire [2: 0] transaction_kind, input wire [19: 0] command, input wire [16: 0] row_base,
    input wire byte_valid, input wire [7: 0] data, output wire byte_ready,
    input wire transaction_end, transaction_good,
    output reg transaction_done, transaction_failed,
    input wire request_valid, input wire [9: 0] request,
    output wire request_ready, output reg request_done, output reg [10: 0] reply,
    output wire line_write, output wire [10: 0] line_address, output wire [23: 0] line_data,
    output wire line_selected, output wire line_hires, output wire line_requires_transparency,
    output reg [31: 0] generation, output wire display_enabled, output reg fault,
    output wire cmd_valid, cmd_write, output wire [31: 0] cmd_address, output wire [8: 0] cmd_beats,
    input wire cmd_ready, done, error,
    output wire [127: 0] write_data, output wire [15: 0] write_byteenable,
    output wire write_valid, input wire write_ready, input wire [127: 0] read_data,
    input wire read_valid, output wire read_ready
    );
    localparam IDLE = 0, ROW = 1, FENCE = 2, FENCING = 3, REGS = 4, FETCH = 5, LAUNCH = 6, READING = 7, REJECT_LINE = 8, WAIT_COPRO = 9;
    reg [3: 0] state;
    reg restart, held_panorama;
    reg [9: 0] held_request;
    reg [8: 0] raster_row, held_pairs, held_rows, held_first, held_left;
    wire geometry_ok = (! (SUPPORT_PANORAMA && display_panorama_compatibility) || (display_pairs == 368 && display_rows <= 236 && display_first_copro == 0 && display_left_pairs == 0)) && display_pairs > 0 && display_pairs <= 384 && display_rows > 0 &&
    { 1'b0, display_rows } + { 1'b0, display_first_copro } <= 290 && display_left_pairs <= 384;
    reg [7: 0] held_copro, held_mask;
    reg [16: 0] held_address;
    reg held_field, held_enabled;
    wire accept = transaction_valid && transaction_ready;
    // A source field is not an HDMI generation boundary when latch preserves
    // the same display state. Likewise, repeated qualified control words leave
    // the raster and line caches usable. Real control/enable changes still force
    // a new row zero; palette/CoPro and image transactions always invalidate.
    wire control_supported = command [3: 0] == 4'h5 && command [19: 18] == 0 &&
    ! command [11] && ! command [7];
    wire control_changes = control_supported && (! enabled || control != command);
    wire frame_changes = enabled != control [10];
    wire transaction_changes = transaction_kind == 2 ? control_changes:
    transaction_kind == 3 ? frame_changes: 1'b1;
    assign transaction_ready = state == IDLE && memory_ready && ! fault;
    assign request_ready = state == IDLE && ! transaction_valid && memory_ready;
    wire row_ready, row_byte_ready, row_done, row_bad, uv, ur;
    wire [20: 0] ua;
    wire [127: 0] ud;
    wire [15: 0] um;
    isevision_fb_protocol_row_writer writer (.clk,.reset_n,.clear (1'b0),
    .row_start (accept && transaction_kind == 0),.command,.row_base,.row_bytes (transaction_bytes [8: 0]),
    .row_ready,
    .byte_valid (byte_valid && state == ROW),.data,.byte_ready (row_byte_ready),
    .row_end (transaction_end && state == ROW),.row_good (transaction_good && transaction_bytes <= 384),
    .write_valid (uv),.write_ready (ur),.write_address (ua),.write_data (ud),.write_byteenable (um),
    .row_done,.row_rejected (row_bad),.rejected_rows ());
    wire ucv, ucw, ucr, ucdone, ucerror, uwv, uwr, urv, urr, fr, fenced, ufailed;
    wire [31: 0] uca;
    wire [8: 0] ucb;
    wire [127: 0] uwd;
    wire [15: 0] uwm;
    isevision_fb_ddr_upload_port upload (.clk,.reset_n,.memory_ready,
    .upload_valid (uv),.upload_ready (ur),.upload_address (ua),.upload_data (ud),.upload_mask (um),
    .fence_valid (state == FENCE),.fence_ready (fr),.fenced,.failed (ufailed),.completed_writes (),.rejected_writes (),
    .cmd_valid (ucv),.cmd_write (ucw),.cmd_address (uca),.cmd_beats (ucb),.cmd_ready (ucr),.done (ucdone),
    .error (ucerror),
    .write_data (uwd),.write_byteenable (uwm),.write_valid (uwv),.write_ready (uwr),.read_data,.read_valid (urv),
    .read_ready (urr));
    wire reg_ready, reg_byte_ready, reg_done, reg_bad, enabled, cpvalid, pw, p8;
    wire [19: 0] control;
    wire [7: 0] cp, rm, vc, pi, pd;
    wire [16: 0] address;
    wire [1: 0] pc;
    isevision_fb_karate_registers registers (.clk,.reset_n,.clear (1'b0),
    .frame_start (accept && transaction_kind == 3),.control_valid (accept && transaction_kind == 2),
    .control_word (command),
    .display_enabled (enabled),.current_control (control),
    .transaction_start (accept && transaction_kind == 1),.transaction_command (command),.transaction_ready (reg_ready),
    .byte_valid (byte_valid && state == REGS),.data,.byte_ready (reg_byte_ready),
    .transaction_end (transaction_end && state == REGS),.transaction_good,.transaction_done (reg_done),
    .transaction_rejected (reg_bad),.rejected_transactions (),
    .copro_index (raster_row),.copro_data (cp),.copro_valid (cpvalid),
    .palette_write (pw),.palette_component (pc),.palette_index (pi),.palette_data (pd),.palette_8bit (p8),
    .read_mask (rm),.video_command (vc),.address_load (address));
    assign byte_ready = state == ROW ? row_byte_ready: state == REGS ? reg_byte_ready: 1'b0;
    assign display_enabled = enabled && memory_initialized && ! fault;
    wire rcv, rcw, rcr, rcdone, rcerror, rrv, rrr, lr, ldone, lw;
    wire [31: 0] rca;
    wire [8: 0] rcb;
    wire [10: 0] lreply;
    wire [10: 0] la;
    wire [23: 0] rgb;
    isevision_fb_protocol_line_reader # (.SUPPORT_PANORAMA (SUPPORT_PANORAMA)) reader (.panorama_compatibility (held_panorama),
    .pairs (held_pairs),.left_pairs (held_left),
    .hidden_line (raster_row < held_first),.clk,.reset_n,.enable (1'b1),
    .request_valid (state == LAUNCH),.request ({ held_request [9], raster_row }),
    .request_ready (lr),.request_done (ldone),.reply (lreply),.copro (held_copro),.address_load (held_address),
    .loaded_field (held_field),
    .cmd_valid (rcv),.cmd_write (rcw),.cmd_address (rca),.cmd_beats (rcb),.cmd_ready (rcr),.done (rcdone),
    .error (rcerror),
    .read_data,.read_valid (rrv),.read_ready (rrr),.line_write (lw),.line_address (la),.line_data (rgb),
    .completed_lines (),.failed_lines ());
    // One owner for the entire line or fenced row, including outstanding responses.
    wire reading = state == LAUNCH || state == READING;
    assign cmd_valid = reading ? rcv: ucv;
    assign cmd_write = reading ? rcw: ucw;
    assign cmd_address = reading ? rca: uca;
    assign cmd_beats = reading ? rcb: ucb;
    assign write_data = uwd;
    assign write_byteenable = uwm;
    assign write_valid = ! reading && uwv;
    assign read_ready = reading ? rrr: urr;
    assign rcr = reading && cmd_ready;
    assign rcdone = reading && done;
    assign rcerror = reading && error;
    assign rrv = reading && read_valid;
    assign ucr = ! reading && cmd_ready;
    assign ucdone = ! reading && done;
    assign ucerror = ! reading && error;
    assign urv = ! reading && read_valid;
    assign uwr = ! reading && write_ready;
    wire [23: 0] compose_rgb;
    wire compose_valid;
    wire [10: 0] compose_address;
    generate if (SUPPORT_PANORAMA) begin: compatibility_pixel_stage
            reg [23: 0] pixel;
            reg [10: 0] pixel_address;
            reg pixel_valid;

            always @ (posedge clk or negedge reset_n) begin
                if (! reset_n) begin
                    pixel <= 0;
                    pixel_address <= 0;
                    pixel_valid <= 0;
                end
                else begin
                    pixel <= rgb;
                    pixel_address <= la;
                    pixel_valid <= lw;
                end
            end
            assign compose_rgb = pixel;
            assign compose_address = pixel_address;
            assign compose_valid = pixel_valid;
        end else begin: direct_pixel
            assign compose_rgb = rgb;
            assign compose_address = la;
            assign compose_valid = lw;
        end
    endgenerate
    reg [10: 0] la1, la2;

    always @ (posedge clk) begin
        la1 <= compose_address;
        la2 <= la1;
    end
    assign line_address = { held_request [0], la2 [9: 0] };
    assign line_hires = held_copro [3];
    isevision_fb_karate_compositor # (.DEFER_AMIGA_SELECTION (DEFER_AMIGA_SELECTION)) compositor (.clk,
    .reset_n,.clear (1'b0),.palette_write (pw),.palette_component (pc),
    .palette_index (pi),.palette_data (pd),.palette_8bit (p8),.in_valid (compose_valid),.display_enable (held_enabled),
    .copro (held_copro),.read_mask (held_mask),.isevision_fb_rgb (compose_rgb),.amiga_rgb (24'd0),
    .amiga_transparent (1'b0),.transparency_valid (1'b0),.out_valid (line_write),.out_rgb (line_data),
    .selected_isevision_fb (line_selected),.requires_transparency (line_requires_transparency),.missing_transparency (),
    .unsupported_mode ());
    // Selection and its transparency requirement travel with RGB into the buffer.
    // Deferred modes are resolved against the aligned Amiga pixel at final scanout.

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= IDLE;
            restart <= 1;
            held_panorama <= 0;
            held_pairs <= 0;
            held_rows <= 0;
            held_first <= 0;
            held_left <= 0;
            generation <= 0;
            fault <= 0;
            held_request <= 0;
            raster_row <= 0;
            held_copro <= 0;
            held_mask <= 0;
            held_address <= 0;
            held_field <= 0;
            held_enabled <= 0;
            transaction_done <= 0;
            transaction_failed <= 0;
            request_done <= 0;
            reply <= 0;
        end else begin
            transaction_done <= 0;
            transaction_failed <= 0;
            request_done <= 0;
            case (state)

                // Accept either a queued upload/control transaction or a display request.
                // Uploads have priority through transaction_ready/request_ready; one owner
                // retains the memory engine until its operation completes.
                IDLE: if (accept) begin
                    if (transaction_changes) begin
                        restart <= 1;
                        generation <= generation + 1'b1;
                    end
                    case (transaction_kind)
                        0: state <= ROW;
                        1: state <= REGS;
                        2: begin
                            transaction_done <= 1;
                            transaction_failed <= ! control_supported;
                        end
                        3: transaction_done <= 1;
                        default: begin
                            transaction_done <= 1;
                            transaction_failed <= 1;
                        end
                    endcase
                end else if (request_valid && request_ready) begin
                    held_request <= request;
                    if (request [8: 0] == 0) begin
                        held_panorama <= SUPPORT_PANORAMA && display_panorama_compatibility;
                        held_pairs <= display_pairs;
                        held_rows <= display_rows;
                        held_first <= display_first_copro;
                        held_left <= display_left_pairs;
                        raster_row <= 0;
                    end else raster_row <= request [8: 0] + held_first;
                    if (! display_enabled || (restart && request [8: 0] != 0) ||
                    (request [8: 0] == 0 ? ! geometry_ok: request [8: 0] >= held_rows)) state <= REJECT_LINE;
                    else state <= WAIT_COPRO;
                end

                // The row writer is still consuming or flushing the payload. A bad row
                // returns a failed transaction; a good row still needs the DDR fence.
                ROW: if (row_done) state <= FENCE;
                else if (row_bad) begin
                    transaction_done <= 1;
                    transaction_failed <= 1;
                    state <= IDLE;
                end

                // Wait for the upload-port fence request to be accepted. This separates
                // FIFO acceptance from persistence of the final DDR write.
                FENCE: if (fr) state <= FENCING;

                // Only the fence completion acknowledges the image transaction.
                // Returning to IDLE now allows a display read of the completed row.
                FENCING: if (fenced) begin
                    transaction_done <= 1;
                    state <= IDLE;
                end

                // Palette/CoPro register writes complete through their own decoder.
                // Forward its error result; do not misreport a malformed block as success.
                REGS: if (reg_done || reg_bad) begin
                    transaction_done <= 1;
                    transaction_failed <= reg_bad;
                    state <= IDLE;
                end

                // Allow the synchronous per-row control RAM address to settle.
                WAIT_COPRO: state <= FETCH;

                // Latch the per-row control/mask/address together. A missing valid
                // control entry produces an invalid row reply instead of stale pixels.
                FETCH: begin
                    // Synchronous CoPro port has observed raster_row for a full clock.
                    state <= LAUNCH;
                    held_copro <= cp;
                    held_mask <= rm;
                    held_address <= address;
                    held_field <= control [8];
                    held_enabled <= display_enabled;
                    if (! cpvalid) state <= REJECT_LINE;
                end

                // Hold the line-read request until accepted. Clearing restart here
                // means the reader has actually begun the new display sequence.
                LAUNCH: if (lr) begin
                    state <= READING;
                    restart <= 0;
                end

                // Wait for the complete line reply. Hidden leading CoPro rows advance
                // the native raster before the visible request is acknowledged. A failed
                // line forces restart so following rows cannot reuse a stale address.
                READING: if (ldone) begin
                    if (lreply [10] && raster_row < held_first) begin
                        raster_row <= raster_row + 1'b1;
                        state <= WAIT_COPRO;
                    end else begin
                        request_done <= 1;
                        reply <= { lreply [10], held_request };
                        state <= IDLE;
                        if (! lreply [10]) restart <= 1;
                    end
                end

                // Complete the request with validity clear. The requester must receive
                // a reply even when the requested line cannot be displayed.
                REJECT_LINE: begin
                    request_done <= 1;
                    reply <= { 1'b0, held_request };
                    state <= IDLE;
                end
            endcase
            if (ufailed) begin
                fault <= 1;
                if (state == ROW || state == FENCE || state == FENCING) begin
                    transaction_done <= 1;
                    transaction_failed <= 1;
                    state <= IDLE;
                end
            end
        end
    end
endmodule

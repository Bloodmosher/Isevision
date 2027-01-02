// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Payload symbol assembly
//
// Collect the qualified symbols into bytes and complete transactions. start and finish delimit
// ownership of a packet; good qualifies its integrity. Consumers must not publish a partially
// assembled packet simply because some bytes arrived.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

`ifndef ISEVISION_FB_PROTOCOL_RECEIVER_SV
`define ISEVISION_FB_PROTOCOL_RECEIVER_SV
// Shared raw-symbol decoder. Geometry comes from a qualified timing adapter,
// never from command suffixes or application identity. Row size is latched at
// window_start. COMMAND_PROFILE 1/2 preserve legacy admission at old call sites;
// zero implements ordinary memory-write/register control-bit semantics.

module isevision_fb_protocol_receiver # (parameter COMMAND_PROFILE = 0, MAX_ROW_BYTES = 384) (
    input wire clk, reset_n, frame_start, control_valid,
    input wire [19: 0] control_word,
    input wire window_start, window_end, symbol_valid, framing_verified,
    input wire image_window, input wire [1: 0] register_row,
    input wire [16: 0] row_base, input wire [23: 0] rgb,
    input wire [8: 0] image_bytes, output reg [8: 0] out_bytes,
    output wire busy,
    output reg start, output reg [2: 0] kind, output reg [19: 0] command,
    output reg [16: 0] out_base, input wire ready,
    output reg byte_valid, output reg [7: 0] data, output reg finish,
    output reg good, input wire source_done, source_failed,
    output reg fault, output reg [31: 0] accepted, rejected, overruns,
    output reg [63: 0] rejection_detail,
    output reg [3: 0] last_reason
    );
    localparam IDLE = 0, COLLECT = 1, NEXT_ROW = 2, WAIT_DONE = 3;
    reg [2: 0] state;
    reg [9: 0] count, symbols;
    reg invalid_pending;
    reg [3: 0] high;
    reg image_kind, copro, qualified;
    reg [1: 0] current_row;
    reg [19: 0] active_control;
    wire [11: 0] colour = { rgb [23: 20], rgb [15: 12], rgb [7: 4] } & 12'heff;
    wire [3: 0] nibble = { rgb [23], rgb [15], rgb [7], rgb [4] };
    reg reg_colour, img_colour;

    always @ * begin
        reg_colour = 0;
        img_colour = 0;
        case (colour)
            12'h000, 12'h067, 12'h06e, 12'h06f, 12'h0f6, 12'h0f7, 12'h0fe, 12'h0ff,
            12'he00, 12'he67, 12'he6e, 12'he6f, 12'hef6, 12'hef7, 12'hefe, 12'heff: reg_colour = 1;
        endcase
        case (colour)
            12'h889, 12'h888, 12'h887, 12'h886, 12'h879, 12'h878, 12'h877, 12'h876,
            12'h689, 12'h688, 12'h687, 12'h686, 12'h679, 12'h678, 12'h677, 12'h676: img_colour = 1;
        endcase
    end
    wire [5: 0] enables = active_control [17: 12];
    wire one_component = (enables != 0) && ((enables & (enables - 6'd1)) == 0);
    // Protocol bits select writes independently. Expansion programming and frame
    // grabbing are not implemented; do not silently interpret them as ordinary data.
    wire core_command = active_control [3: 0] == 4'h5 && ! active_control [18] && ! active_control [11];
    wire legacy_image = active_control [19: 18] == 0 && one_component &&
    (COMMAND_PROFILE == 2 ? active_control [11: 0] == 12'h255:
    (active_control [11: 0] == 12'h275 || active_control [11: 0] == 12'h375));
    wire image_command = COMMAND_PROFILE == 0 ? (core_command && enables != 0): legacy_image;
    wire register_supported = COMMAND_PROFILE == 0 ? (core_command && active_control [4]):
    (legacy_image || (active_control [19: 11] == 0 && ! active_control [8] && ! active_control [7] &&
    (active_control [6: 0] == 7'h55 || active_control [6: 0] == 7'h75)));
    wire tail = copro && current_row == 2;
    wire span = ! tail || symbols < 72 || symbols >= 696;

    wire [9: 0] limit = image_kind ? { out_bytes, 1'b0 }: (! copro && current_row == 3) ? 10'd648: 10'd704;
    wire bad_symbol = image_kind ? ! img_colour: (span && (! reg_colour || (symbols [2: 0] < 2 && nibble != 15)));
    wire emit_byte = image_kind ? symbols [0]: (span && symbols [2: 0] >= 3 && symbols [0]);
    wire [7: 0] decoded = { high, (image_kind ? ~ nibble: nibble) };
    assign busy = state != IDLE;

    task reject_packet (input [3: 0] reason);
        begin
            rejected <= rejected + 1'b1;
            last_reason <= reason;
            if (rejected == 0) rejection_detail <= { 8'd0, rgb, reason, current_row, symbols, count, image_kind, copro, state, 1'b0 };
            if (state == COLLECT || state == NEXT_ROW) begin
                finish <= 1;
                good <= 0;
                invalid_pending <= 1;
                state <= WAIT_DONE;
            end else state <= IDLE;
        end
    endtask

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= IDLE;
            count <= 0;
            symbols <= 0;
            high <= 0;
            invalid_pending <= 0;
            good <= 0;
            image_kind <= 0;
            copro <= 0;
            qualified <= 0;
            current_row <= 0;
            active_control <= 0;
            out_bytes <= 0;
            start <= 0;
            kind <= 0;
            command <= 0;
            out_base <= 0;
            byte_valid <= 0;
            data <= 0;
            finish <= 0;
            rejection_detail <= 0;
            fault <= 0;
            accepted <= 0;
            rejected <= 0;
            overruns <= 0;
            last_reason <= 0;
        end else begin
            start <= 0;
            byte_valid <= 0;
            finish <= 0;
            if (frame_start) qualified <= 0;
            else if (control_valid) begin
                active_control <= control_word;
                qualified <= 1;
            end
            // A complete immutable packet may drain through a new frame/control.
            // A second payload window while draining cannot overwrite its storage.
            if (window_start && state == WAIT_DONE) begin
                fault <= 1;
                overruns <= overruns + 1'b1;
                last_reason <= 8;
            end
            if ((frame_start || control_valid) && (state == COLLECT || state == NEXT_ROW)) reject_packet (6);
            else case (state)
                IDLE: if (window_start && ! fault) begin
                    if (frame_start || control_valid || symbol_valid || window_end || ! qualified || ! framing_verified) reject_packet (1);
                    else if (image_window ? (! image_command || image_bytes == 0 || image_bytes > MAX_ROW_BYTES): (! register_supported || register_row != 1)) reject_packet (2);
                    else if (! ready) begin
                        fault <= 1;
                        overruns <= overruns + 1'b1;
                        last_reason <= 8;
                    end
                    else begin
                        start <= 1;
                        invalid_pending <= 0;
                        state <= COLLECT;
                        count <= 0;
                        symbols <= 0;
                        high <= 0;
                        out_bytes <= image_bytes;
                        image_kind <= image_window;
                        copro <= active_control [5];
                        current_row <= register_row;
                        kind <= image_window ? 0: 1;
                        command <= active_control;
                        out_base <= image_window ? row_base: 17'd0;
                    end
                end
                COLLECT: begin
                    if (window_start || ! framing_verified) reject_packet (1);
                    else if (window_end) begin
                        if (symbol_valid || symbols != limit) reject_packet (3);
                        else if (image_kind || (copro && current_row == 2) || (! copro && current_row == 3)) begin
                            if (count != (image_kind ? { 1'b0, out_bytes }: copro ? 294: 771)) reject_packet (3);
                            else begin
                                finish <= 1;
                                good <= 1;
                                state <= WAIT_DONE;
                            end
                        end else state <= NEXT_ROW;
                    end else if (symbol_valid) begin
                        if (symbols >= limit) reject_packet (3);
                        else if (bad_symbol) reject_packet (4);
                        else begin
                            symbols <= symbols + 1'b1;
                            if (! symbols [0]) high <= image_kind ? ~ nibble: nibble;
                            if (emit_byte) begin
                                if (count >= 771) reject_packet (3);
                                else begin
                                    count <= count + 1'b1;
                                    byte_valid <= 1;
                                    data <= decoded;
                                end
                            end
                        end
                    end
                end
                NEXT_ROW: if (window_start) begin
                    if (! framing_verified || image_window || register_row != current_row + 1'b1 || symbol_valid || window_end) reject_packet (5);
                    else begin
                        current_row <= register_row;
                        symbols <= 0;
                        state <= COLLECT;
                    end
                end
                WAIT_DONE: if (source_done) begin
                    state <= IDLE;
                    if (! invalid_pending) begin
                        if (source_failed) begin
                            fault <= 1;
                            rejected <= rejected + 1'b1;
                            last_reason <= 7;
                        end
                        else accepted <= accepted + 1'b1;
                    end
                end
            endcase
        end
    end
endmodule

`endif

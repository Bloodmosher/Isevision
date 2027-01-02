// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Palette and display registers
//
// Decode the existing palette and display-control packet format. Persistent palette contents let
// software animate colors without replacing image bytes. Register writes must preserve component
// ordering and the established protocol address meanings.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Commit complete decoded register transactions, not raw video candidates.
// Palette stream: 3-byte header then 256 RGB triples (771 bytes).
// CoPro stream: 290 instructions, one unused byte, 17-bit address triplet
// (294 bytes). The framing adapter must remove FF markers and unused gaps.
// A bad/truncated transaction leaves every persistent register unchanged.

module isevision_fb_karate_registers (
    input wire clk, reset_n, clear, frame_start,
    input wire control_valid, input wire [19: 0] control_word,
    output reg display_enabled, output reg [19: 0] current_control,
    input wire transaction_start, input wire [19: 0] transaction_command,
    output wire transaction_ready, input wire byte_valid, input wire [7: 0] data,
    output wire byte_ready, input wire transaction_end, transaction_good,
    output reg transaction_done, transaction_rejected,
    output reg [31: 0] rejected_transactions,
    input wire [8: 0] copro_index, output reg [7: 0] copro_data, output reg copro_valid,
    output wire palette_write, output wire [1: 0] palette_component,
    output wire [7: 0] palette_index, palette_data, output wire palette_8bit,
    output reg [7: 0] read_mask, video_command, output reg [16: 0] address_load
    );
    localparam IDLE = 0, COLLECT = 1, FETCH = 2, COMMIT = 3;
    reg [1: 0] state;
    (* ramstyle = "M10K" *) reg [7: 0] staging [0: 770];
    (* ramstyle = "M10K" *) reg [7: 0] copro [0: 289];
    reg [7: 0] commit_data;
    reg [16: 0] address_work;
    wire [8: 0] safe_copro_index = copro_index < 290 ? copro_index: 9'd0;
    reg [289: 0] copro_initialized;
    reg [9: 0] count, cursor;
    reg kind, bad, latched;
    reg [7: 0] pal_pointer;
    reg [1: 0] pal_channel;
    wire [9: 0] expected_count = kind ? 10'd294: 10'd771;
    assign transaction_ready = state == IDLE && reset_n && ! clear;
    assign byte_ready = state == COLLECT && reset_n && ! clear;
    assign palette_write = state == COMMIT && ! kind && cursor >= 3 && reset_n && ! clear;
    assign palette_component = pal_channel;
    assign palette_index = pal_pointer;
    assign palette_data = commit_data;
    assign palette_8bit = video_command [4];

    always @ (posedge clk) begin
        copro_data <= copro [safe_copro_index];
        commit_data <= staging [cursor];
        if (state == COLLECT && byte_valid && count < 771 && reset_n && ! clear) staging [count] <= data;
        if (state == COMMIT && kind && cursor < 290 && reset_n && ! clear) copro [cursor] <= commit_data;
    end

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= IDLE;
            count <= 0;
            cursor <= 0;
            kind <= 0;
            bad <= 0;
            latched <= 0;
            display_enabled <= 0;
            current_control <= 0;
            copro_initialized <= 0;
            copro_valid <= 0;
            pal_pointer <= 0;
            pal_channel <= 0;
            address_work <= 0;
            read_mask <= 0;
            video_command <= 0;
            address_load <= 0;
            transaction_done <= 0;
            transaction_rejected <= 0;
            rejected_transactions <= 0;
        end else if (clear) begin
            state <= IDLE;
            count <= 0;
            cursor <= 0;
            latched <= 0;
            display_enabled <= 0;
            current_control <= 0;
            copro_initialized <= 0;
            copro_valid <= 0;
            read_mask <= 0;
            video_command <= 0;
            address_load <= 0;
            transaction_done <= 0;
            transaction_rejected <= 0;
            rejected_transactions <= 0;
        end else begin
            transaction_done <= 0;
            transaction_rejected <= 0;
            copro_valid <= copro_index < 290 ? copro_initialized [copro_index]: 1'b0;
            if (frame_start) display_enabled <= latched;
            if (control_valid && control_word [3: 0] == 5 && control_word [19: 18] == 0 && ! control_word [11] && ! control_word [7]) begin
                current_control <= control_word;
                latched <= control_word [10];
                display_enabled <= 1;
            end
            case (state)
                IDLE: if (transaction_start) begin
                    kind <= transaction_command [5];
                    count <= 0;
                    state <= COLLECT;
                    bad <= transaction_command [3: 0] != 5 || ! transaction_command [4] || transaction_command [19: 18] != 0 || transaction_command [11] || transaction_command [7];
                end
                COLLECT: begin
                    if (byte_valid) begin
                        if (count >= 771) bad <= 1;
                        if (count < 1023) count <= count + 1'b1;
                    end
                    if (transaction_end) begin
                        if (transaction_good && ! bad && ! byte_valid && count == expected_count) begin
                            state <= FETCH;
                            cursor <= 0;
                            pal_channel <= 0;
                            address_work <= 0;
                        end else begin
                            state <= IDLE;
                            transaction_rejected <= 1;
                            rejected_transactions <= rejected_transactions + 1'b1;
                        end
                    end
                end
                FETCH: state <= COMMIT;
                COMMIT: begin
                    if (kind) begin
                        if (cursor < 290) copro_initialized [cursor] <= 1;
                        // Byte 290 is deliberately not assigned an undocumented function.
                        if (cursor >= 291) address_work <= { address_work [8: 0], commit_data };
                        if (cursor == 293) address_load <= { address_work [8: 0], commit_data };
                    end else begin
                        if (cursor == 0) pal_pointer <= commit_data;
                        if (cursor == 1) read_mask <= commit_data;
                        if (cursor == 2) video_command <= commit_data;
                        if (cursor >= 3) begin
                            if (pal_channel == 2) begin
                                pal_channel <= 0;
                                pal_pointer <= pal_pointer + 1'b1;
                            end
                            else pal_channel <= pal_channel + 1'b1;
                        end
                    end
                    if (cursor == expected_count - 1'b1) begin
                        state <= IDLE;
                        transaction_done <= 1;
                    end
                    else begin
                        cursor <= cursor + 1'b1;
                        state <= FETCH;
                    end
                end
            endcase
        end
    end
endmodule

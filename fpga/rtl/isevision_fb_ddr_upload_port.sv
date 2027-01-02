// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Upload-to-DDR adapter
//
// Pack incoming upload bytes into the wider DDR write interface. Byte enables preserve untouched
// lanes at alignment boundaries. The ready/valid handshake determines whether a byte or beat
// actually transfers; merely asserting valid does not advance ownership.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Bridge validated row-writer beats to the Isevision framebuffer DDR command client.
// Same memory clock on both sides. A future capture FIFO must cross clocks.
// Completion fence reads back the last written word, matching native-video
// publication discipline. Never publish an image until fenced && !failed.

module isevision_fb_ddr_upload_port (
    input wire clk, reset_n, memory_ready,
    input wire upload_valid, output wire upload_ready, input wire [20: 0] upload_address,
    input wire [127: 0] upload_data, input wire [15: 0] upload_mask,
    input wire fence_valid, output wire fence_ready, output reg fenced, failed,
    output reg [31: 0] completed_writes, rejected_writes,
    output wire cmd_valid, cmd_write, output wire [31: 0] cmd_address, output wire [8: 0] cmd_beats,
    input wire cmd_ready, done, error,
    output wire [127: 0] write_data, output wire [15: 0] write_byteenable,
    output wire write_valid, input wire write_ready,
    input wire [127: 0] read_data, input wire read_valid, output wire read_ready
    );
    localparam IDLE = 0, WRITE_CMD = 1, WRITE_DATA = 2, WRITE_DONE = 3, FENCE_CMD = 4, FENCE_DATA = 5, FENCE_DONE = 6;
    reg [2: 0] state;
    reg [20: 0] address;
    reg [127: 0] held;
    reg [15: 0] mask;
    reg have_last, bad_read, saw_read;
    wire legal = upload_address [3: 0] == 0 && upload_address < 21'h180000 && upload_mask != 0;
    wire [127: 0] compare_mask;
    genvar b;
    generate for (b = 0; b < 16; b = b + 1) begin: byte_masks
            assign compare_mask [b * 8 +: 8] = { 8 { mask [b] } };
        end
    endgenerate
    assign upload_ready = state == IDLE && memory_ready && ! fence_valid;
    assign fence_ready = state == IDLE && memory_ready;
    assign cmd_valid = state == WRITE_CMD || state == FENCE_CMD;
    assign cmd_write = state == WRITE_CMD;
    assign cmd_address = 32'h33000000 + { 11'd0, address };
    assign cmd_beats = 9'd1;
    assign write_data = held;
    assign write_byteenable = mask;
    assign write_valid = state == WRITE_DATA;
    assign read_ready = state == FENCE_DATA;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= IDLE;
            address <= 0;
            held <= 0;
            mask <= 0;
            have_last <= 0;
            bad_read <= 0;
            saw_read <= 0;
            fenced <= 0;
            failed <= 0;
            completed_writes <= 0;
            rejected_writes <= 0;
        end
        else begin
            fenced <= 0;
            case (state)
                IDLE: begin
                    if (fence_valid && fence_ready) begin
                        if (have_last && ! failed) begin
                            state <= FENCE_CMD;
                            bad_read <= 0;
                            saw_read <= 0;
                        end
                        else begin
                            failed <= 1;
                            rejected_writes <= rejected_writes + 1'b1;
                        end
                    end else if (upload_valid && upload_ready) begin
                        if (legal && ! failed) begin
                            address <= upload_address;
                            held <= upload_data;
                            mask <= upload_mask;
                            state <= WRITE_CMD;
                        end
                        else begin
                            failed <= 1;
                            rejected_writes <= rejected_writes + 1'b1;
                        end
                    end
                end
                WRITE_CMD: if (cmd_ready) state <= WRITE_DATA;
                WRITE_DATA: if (write_ready) state <= WRITE_DONE;
                WRITE_DONE: if (done) begin
                    state <= IDLE;
                    if (error) failed <= 1;
                    else begin
                        have_last <= 1;
                        completed_writes <= completed_writes + 1'b1;
                    end
                end
                FENCE_CMD: if (cmd_ready) state <= FENCE_DATA;
                FENCE_DATA: if (read_valid) begin
                    bad_read <= ((read_data & compare_mask) !== (held & compare_mask));
                    saw_read <= 1;
                    state <= FENCE_DONE;
                end
                FENCE_DONE: if (done) begin
                    state <= IDLE;
                    if (error || bad_read || ! saw_read) failed <= 1;
                    else fenced <= 1;
                end
            endcase
            // Rejected commands complete without data; do not wait forever for a beat.
            if (done && error && (state == WRITE_DATA || state == FENCE_DATA)) begin
                failed <= 1;
                state <= IDLE;
            end
        end
    end
endmodule

// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Avalon burst transport
//
// Hold an Avalon request stable while waitrequest is asserted. Count accepted beats rather than
// elapsed clocks. Read response validity is independent of command acceptance and may arrive
// later; completion must account for every requested beat.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// One outstanding burst; byte-addressed, 128-bit Avalon-MM.
// Upstream write producer obeys ready/valid (hold data until accepted).
// Entire read burst is buffered: Avalon readdatavalid cannot be backpressured.
// The HPS adapter must translate address units if its export is word-addressed.

module avalon_burst_master # (
    parameter integer MAX_BEATS = 256
    ) (
    input logic clk, reset_n, memory_ready,
    input logic cmd_valid, cmd_write,
    input logic [31: 0] cmd_address,
    input logic [8: 0] cmd_beats,
    output logic cmd_ready, done, error,
    input logic [127: 0] write_data,
    input logic [15: 0] write_byteenable,
    input logic write_valid,
    output logic write_ready,
    output logic [127: 0] read_data,
    output logic read_valid,
    input logic read_ready,
    output logic [31: 0] av_address,
    output logic [8: 0] av_burstcount,
    output logic [127: 0] av_writedata,
    output logic [15: 0] av_byteenable,
    output logic av_read, av_write,
    input logic av_waitrequest,
    input logic [127: 0] av_readdata,
    input logic av_readdatavalid
    );
    typedef enum logic [2: 0] { IDLE, WRITE_BURST, READ_COMMAND, READ_RESPONSES, PREFETCH, DRAIN } state_t;
    state_t state;
    logic [8: 0] count, received, drained;
    (* ramstyle = "M10K, no_rw_check" *) logic [127: 0] buffer_mem [0: MAX_BEATS - 1];
    localparam integer BUFFER_AW = $clog2 (MAX_BEATS);
    wire [BUFFER_AW - 1: 0] read_index = state == PREFETCH ? drained [BUFFER_AW - 1: 0]: drained [BUFFER_AW - 1: 0] + 1'b1;
    wire read_enable = state == PREFETCH || (state == DRAIN && read_ready && drained + 9'd1 < av_burstcount);
    assign cmd_ready = (state == IDLE) && memory_ready;
    assign av_byteenable = (state == WRITE_BURST) ? write_byteenable: 16'hffff;
    assign av_writedata = write_data;
    assign av_write = (state == WRITE_BURST) && write_valid;
    assign write_ready = (state == WRITE_BURST) && ! av_waitrequest;
    assign av_read = (state == READ_COMMAND);
    assign read_valid = (state == DRAIN);
    // Separate synchronous RAM ports. Drain starts after the entire burst has
    // arrived, so read/write collisions and inferred bypass logic are unnecessary.

    always_ff @ (posedge clk) begin
        if (state == READ_COMMAND && ! av_waitrequest && av_readdatavalid)
        buffer_mem [0] <= av_readdata;
        else if (state == READ_RESPONSES && av_readdatavalid)
        buffer_mem [received] <= av_readdata;
        if (read_enable) read_data <= buffer_mem [read_index];
    end

    always_ff @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= IDLE;
            done <= 0;
            error <= 0;
            count <= 0;
            received <= 0;
            drained <= 0;
            av_address <= 0;
            av_burstcount <= 0;
        end else begin
            done <= 0;
            error <= 0;
            case (state)
                IDLE: if (cmd_valid && cmd_ready) begin
                    if (cmd_address [3: 0] != 0 || cmd_beats == 0 || cmd_beats > MAX_BEATS) begin
                        done <= 1;
                        error <= 1;
                    end else begin
                        av_address <= cmd_address;
                        av_burstcount <= cmd_beats;
                        count <= 0;
                        received <= 0;
                        drained <= 0;
                        state <= cmd_write ? WRITE_BURST: READ_COMMAND;
                    end
                end
                WRITE_BURST: if (av_write && ! av_waitrequest) begin
                    if (count + 1 == av_burstcount) begin
                        state <= IDLE;
                        done <= 1;
                    end
                    else count <= count + 9'd1;
                end
                READ_COMMAND: if (! av_waitrequest) begin
                    state <= READ_RESPONSES;
                    // Accept a zero-latency first response as well.
                    if (av_readdatavalid) begin
                        received <= 1;
                        if (av_burstcount == 1) state <= PREFETCH;
                    end
                end
                READ_RESPONSES: if (av_readdatavalid) begin
                    received <= received + 9'd1;
                    if (received + 1 == av_burstcount) state <= PREFETCH;
                end
                PREFETCH: state <= DRAIN;
                DRAIN: if (read_ready) begin
                    if (drained + 1 == av_burstcount) begin
                        state <= IDLE;
                        done <= 1;
                    end
                    else drained <= drained + 9'd1;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule

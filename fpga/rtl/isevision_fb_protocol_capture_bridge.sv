// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Transaction clock-domain crossing
//
// Transfer packet metadata and payload ownership between capture and memory clocks.
// Acknowledgement returns only after the receiving side has accepted or completed the
// corresponding operation. Synchronizers handle control transitions; the payload must remain
// stable for the mailbox/FIFO ownership interval.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

`ifndef ISEVISION_FB_PROTOCOL_CAPTURE_BRIDGE_SV
`define ISEVISION_FB_PROTOCOL_CAPTURE_BRIDGE_SV
// Transaction length crosses domains in the same immutable mailbox packet as
// command and address. No asynchronous row-size signal reaches the DDR writer.

module isevision_fb_protocol_capture_bridge # (parameter FAST_READ = 0, parameter RELEASE_AFTER_COPY = 0,
    parameter ALLOW_BATCH_BEGIN = 0) (
    input wire reset_n, capture_clk, memory_clk,
    input wire [8: 0] row_bytes, output wire [9: 0] transaction_bytes,
    input wire start, input wire [2: 0] kind, input wire [19: 0] command, input wire [16: 0] row_base,
    output wire ready, input wire byte_valid, input wire [7: 0] data,
    input wire finish, good, output reg source_fault, output reg [31: 0] rejected,
    output wire transaction_valid, input wire transaction_ready,
    output wire [2: 0] transaction_kind, output wire [19: 0] transaction_command,
    output wire [16: 0] transaction_base,
    output wire out_byte_valid, input wire out_byte_ready, output wire [7: 0] out_data,
    output wire transaction_end, transaction_good, input wire transaction_done, transaction_failed,
    output reg source_done, source_failed
    );
    wire cap_reset, mem_reset;
    reset_release cr (.clk (capture_clk),.async_reset_n (reset_n),.reset_n (cap_reset));
    reset_release mr (.clk (memory_clk),.async_reset_n (reset_n),.reset_n (mem_reset));
    (* ramstyle = "M10K" *) reg [7: 0] storage [0: 770];
    reg collecting, bad, send;
    reg [9: 0] count;
    reg [39: 0] header;
    reg [49: 0] packet;
    wire busy, completed, dvalid, dready, ddone;
    wire [49: 0] request;
    wire response;
    reg [3: 0] guard;
    reg late_failure;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] failure_sync;

    always @ (posedge capture_clk or negedge cap_reset)
    if (! cap_reset) failure_sync <= 0;
    else failure_sync <= { failure_sync [1: 0], late_failure };
    assign ready = guard [3] && ! collecting && ! busy && ! send && ! source_fault && ! failure_sync [2];
    reg [8: 0] held_row_bytes;
    wire [9: 0] expected = header [39: 37] == 0 ? { 1'b0, held_row_bytes }: header [39: 37] == 1 ? (header [22] ? 10'd294: 10'd771): 10'd0;
    // header = {kind, command, row_base}; command[5] is header[22].

    always @ (posedge capture_clk) if (collecting && byte_valid && count < 771) storage [count] <= data;

    always @ (posedge capture_clk or negedge cap_reset) begin
        if (! cap_reset) begin
            held_row_bytes <= 0;
            collecting <= 0;
            bad <= 0;
            send <= 0;
            count <= 0;
            header <= 0;
            packet <= 0;
            source_fault <= 0;
            rejected <= 0;
            guard <= 0;
            source_done <= 0;
            source_failed <= 0;
        end
        else begin
            guard <= { guard [2: 0], 1'b1 };
            send <= 0;
            source_done <= 0;
            source_failed <= 0;
            if (failure_sync [2]) source_fault <= 1;
            if (completed) begin
                source_done <= 1;
                source_failed <= response;
            end
            if (start) begin
                if (ready) begin
                    header <= { kind, command, row_base };
                    count <= 0;
                    held_row_bytes <= row_bytes;
                    bad <= byte_valid || finish || (kind == 0 && (row_bytes == 0 || row_bytes > 384));
                    if (kind <= 1) collecting <= 1;
                    else if ((kind <= 4 || (ALLOW_BATCH_BEGIN && kind == 5)) && ! byte_valid && ! finish) begin
                        packet <= { 10'd0, kind, command, row_base };
                        send <= 1;
                    end
                    else begin
                        rejected <= rejected + 1'b1;
                        source_done <= 1;
                        source_failed <= 1;
                    end
                end else begin
                    source_fault <= 1;
                    if (collecting) bad <= 1;
                end
            end
            if (collecting) begin
                if (byte_valid) begin
                    if (count < 1023) count <= count + 1'b1;
                    if (count >= 771) bad <= 1;
                end
                if (finish) begin
                    collecting <= 0;
                    if (good && ! bad && ! source_fault && ! start && ! byte_valid && count == expected) begin
                        packet <= { count, header };
                        send <= 1;
                    end
                    else begin
                        rejected <= rejected + 1'b1;
                        source_done <= 1;
                        source_failed <= 1;
                    end
                end
            end
        end
    end
    cdc_mailbox # (.REQUEST_BITS (50),.REPLY_BITS (1)) mailbox (.reset_n,.source_clk (capture_clk),.destination_clk (memory_clk),
    .send,.request (packet),.busy,.completed,.reply (response),.destination_valid (dvalid),.destination_ready (dready),
    .destination_request (request),.destination_done (ddone),.destination_reply (transaction_failed));
    localparam IDLE = 0, BEGIN_TX = 1, LOAD = 2, DATA = 3, END_TX = 4, WAIT_TX = 5;
    reg [2: 0] state;
    reg [49: 0] held;
    reg [9: 0] cursor;
    reg [7: 0] byte_data;
    // With FAST_READ, prefetch the next byte on the same edge that consumes
    // the current byte. A stalled destination rereads the current address.
    wire advance_read = FAST_READ && state == DATA && out_byte_ready && cursor + 1'b1 < held [49: 40];
    wire [9: 0] read_cursor = advance_read ? cursor + 1'b1: cursor;

    always @ (posedge memory_clk) byte_data <= storage [read_cursor];
    assign dready = state == IDLE;
    assign transaction_valid = state == BEGIN_TX;
    assign transaction_bytes = held [49: 40];
    assign transaction_kind = held [39: 37];
    assign transaction_command = held [36: 17];
    assign transaction_base = held [16: 0];
    assign out_byte_valid = state == DATA;
    assign out_data = byte_data;
    assign transaction_end = state == END_TX;
    assign transaction_good = 1;
    // The consumer owns a separate complete packet by END_TX. Optional early
    // mailbox acknowledgement releases capture RAM, not DDR completion. The next
    // mailbox request remains queued until WAIT_TX completes; publication/control
    // therefore cannot overtake writes or their fence. Late failures are sticky.
    assign ddone = RELEASE_AFTER_COPY && held [49: 40] != 0 ? state == END_TX: state == WAIT_TX && transaction_done;

    always @ (posedge memory_clk or negedge mem_reset)
    if (! mem_reset) late_failure <= 0;
    else if (RELEASE_AFTER_COPY && state == WAIT_TX && transaction_done && transaction_failed) late_failure <= 1;

    always @ (posedge memory_clk or negedge mem_reset) begin
        if (! mem_reset) begin
            state <= IDLE;
            held <= 0;
            cursor <= 0;
        end
        else case (state)
            IDLE: if (dvalid) begin
                held <= request;
                cursor <= 0;
                state <= BEGIN_TX;
            end
            BEGIN_TX: if (transaction_ready) state <= held [49: 40] == 0 ? WAIT_TX: LOAD;
            LOAD: state <= DATA;
            DATA: if (out_byte_ready) begin
                if (cursor + 1'b1 == held [49: 40]) state <= END_TX;
                else begin
                    cursor <= cursor + 1'b1;
                    state <= FAST_READ ? DATA: LOAD;
                end
            end
            END_TX: state <= WAIT_TX;
            WAIT_TX: if (transaction_done) state <= IDLE;
        endcase
    end
endmodule

`endif

// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Decoupling input raster from memory service
//
// A raster cannot pause while DDR is busy. Queue complete event metadata and payload ownership
// so the memory side can drain work later. Full/overflow conditions are explicit faults rather
// than silent overwrites of an event still in flight.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

`ifndef ISEVISION_FB_PROTOCOL_EVENT_QUEUE_SV
`define ISEVISION_FB_PROTOCOL_EVENT_QUEUE_SV
// Preserve frame/control/validated-payload order independently of applications.
// Length belongs to the owned payload bank and travels with that packet.

module isevision_fb_protocol_event_queue (
    input wire clk, reset_n,
    input wire [8: 0] payload_row_bytes, output wire [8: 0] row_bytes,
    input wire frame_event, control_event, input wire [19: 0] control_word,
    input wire batch_event, input wire [2: 0] batch_kind,
    input wire [19: 0] batch_command, input wire [16: 0] batch_base,
    input wire payload_start, input wire [2: 0] payload_kind,
    input wire [19: 0] payload_command, input wire [16: 0] payload_base,
    output wire payload_ready, input wire payload_byte_valid, input wire [7: 0] payload_data,
    input wire payload_finish, payload_good, output reg payload_done, payload_failed,
    output wire start, output wire [2: 0] kind, output wire [19: 0] command,
    output wire [16: 0] row_base, input wire ready,
    output wire byte_valid, output wire [7: 0] data, output wire finish, good,
    input wire source_done, source_failed, source_fault,
    output reg fault, output reg [4: 0] queued, output reg [31: 0] delivered
    );
    localparam IDLE = 0, HEADER = 1, LOAD = 2, DATA = 3, END_PACKET = 4, WAIT_DONE = 5;
    reg [2: 0] state;
    // Sixteen headers, two payload banks. Metadata can arrive while payload is
    // collected, copied, or awaiting acknowledgement. Headers never overtake it.
    reg [40: 0] headers [0: 15];
    reg [3: 0] rd, wr;
    (* ramstyle = "M10K" *) reg [7: 0] storage [0: 2047];
    reg [1: 0] owned, complete, discarded;
    reg collecting, capture_bank, capture_register;
    reg [9: 0] count, expected, cursor;
    reg [9: 0] lengths [0: 1];
    wire free_bank = owned [0];
    wire head_bank = headers [rd] [40];
    wire [9: 0] length = lengths [head_bank];
    reg [7: 0] read_data;
    wire head_payload = headers [rd] [39: 37] <= 1;
    // Rejected register packets never leave local custody. Drop only their
    // ordered header; preserve surrounding control/frame events and good banks.
    wire discard_head = state == IDLE && queued != 0 && head_payload && complete [head_bank] && discarded [head_bank];
    wire pop = discard_head || (state == WAIT_DONE && source_done && ! source_failed && ! source_fault && ! fault);
    wire [2: 0] incoming = { 2'd0, frame_event } + { 2'd0, control_event } +
    { 2'd0, batch_event } + { 2'd0, payload_start };
    wire [5: 0] next_count = { 1'b0, queued } + incoming - (pop ? 6'd1: 6'd0);
    // Keep headroom for a receiver's registered start one clock after admission,
    // including up to three metadata events on each of those two clocks.
    assign payload_ready = reset_n && ! fault && ! source_fault && owned != 2'b11 && ! collecting && queued <= 9;
    wire bad_header = payload_start && (owned == 2'b11 || collecting || payload_kind > 1 || payload_byte_valid || payload_finish ||
    (payload_kind == 0 && (payload_row_bytes == 0 || payload_row_bytes > 384)));
    wire bad_stream = (payload_byte_valid && (! collecting || count >= expected)) ||
    (payload_finish && (! collecting || payload_byte_valid || (! payload_good && ! capture_register) || (payload_good && count != expected)));
    wire bad_batch = batch_event && batch_kind != 4 && batch_kind != 5;
    wire failed_now = source_fault || (source_done && source_failed) || next_count > 16 || bad_header || bad_stream || bad_batch;
    // Block even a same-cycle overflow from launching another transaction.
    assign start = state == HEADER && ready && ! fault && ! failed_now;
    assign row_bytes = kind == 0 ? length [8: 0]: 9'd0;
    assign kind = headers [rd] [39: 37];
    assign command = headers [rd] [36: 17];
    assign row_base = headers [rd] [16: 0];
    assign byte_valid = state == DATA && ! fault && ! failed_now;
    assign data = read_data;
    assign finish = state == END_PACKET && ! fault && ! failed_now;
    assign good = 1'b1;
    wire [9: 0] read_offset = state == DATA && cursor + 1'b1 < length ? cursor + 1'b1: cursor;

    always @ (posedge clk) begin
        read_data <= storage [{ head_bank, read_offset }];
        if (collecting && payload_byte_valid && count < 771 && ! fault && ! failed_now) storage [{ capture_bank, count }] <= payload_data;
    end
    reg [3: 0] slot;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= IDLE;
            rd <= 0;
            wr <= 0;
            queued <= 0;
            delivered <= 0;
            fault <= 0;
            owned <= 0;
            collecting <= 0;
            complete <= 0;
            discarded <= 0;
            capture_register <= 0;
            count <= 0;
            lengths [0] <= 0;
            lengths [1] <= 0;
            expected <= 0;
            cursor <= 0;
            capture_bank <= 0;
            payload_done <= 0;
            payload_failed <= 0;
        end else begin
            payload_done <= 0;
            payload_failed <= 0;
            if (! fault) begin
                if (failed_now) begin
                    fault <= 1;
                    state <= IDLE;
                    collecting <= 0;
                    if (collecting || payload_start) begin
                        payload_done <= 1;
                        payload_failed <= 1;
                    end
                end else begin
                    queued <= next_count [4: 0];
                    slot = wr;
                    if (frame_event) begin
                        headers [slot] <= { 1'b0, 3'd3, 37'd0 };
                        slot = slot + 1'b1;
                    end
                    if (control_event) begin
                        headers [slot] <= { 1'b0, 3'd2, control_word, 17'd0 };
                        slot = slot + 1'b1;
                    end
                    if (batch_event) begin
                        headers [slot] <= { 1'b0, batch_kind, batch_command, batch_base };
                        slot = slot + 1'b1;
                    end
                    if (payload_start) begin
                        headers [slot] <= { free_bank, payload_kind, payload_command, payload_base };
                        slot = slot + 1'b1;
                        owned [free_bank] <= 1;
                        discarded [free_bank] <= 0;
                        capture_register <= payload_kind == 1 && payload_command [17: 12] == 0;
                        capture_bank <= free_bank;
                        collecting <= 1;
                        complete [free_bank] <= 0;
                        count <= 0;
                        expected <= payload_kind == 0 ? { 1'b0, payload_row_bytes }: payload_command [5] ? 10'd294: 10'd771;
                    end
                    wr <= slot;
                    if (collecting && payload_byte_valid) count <= count + 1'b1;
                    // Acknowledge local validated custody, not DDR completion. This lets
                    // the receiver accept the next physical row while the other bank drains.
                    // A later bridge/session failure is sticky and must mask publication.
                    if (payload_finish) begin
                        complete [capture_bank] <= 1;
                        discarded [capture_bank] <= ! payload_good;
                        collecting <= 0;
                        lengths [capture_bank] <= count;
                        payload_done <= 1;
                        payload_failed <= ! payload_good;
                    end
                    case (state)
                        IDLE: if (discard_head) begin
                            rd <= rd + 1'b1;
                            owned [head_bank] <= 0;
                            complete [head_bank] <= 0;
                            discarded [head_bank] <= 0;
                        end else if (queued != 0 && (! head_payload || complete [head_bank])) begin
                            state <= HEADER;
                            cursor <= 0;
                        end
                        HEADER: if (start) state <= head_payload ? LOAD: WAIT_DONE;
                        LOAD: state <= DATA;
                        DATA: if (cursor + 1'b1 == length) state <= END_PACKET;
                        else cursor <= cursor + 1'b1;
                        END_PACKET: state <= WAIT_DONE;
                        WAIT_DONE: if (pop) begin
                            state <= IDLE;
                            rd <= rd + 1'b1;
                            delivered <= delivered + 1'b1;
                            if (head_payload) begin
                                owned [head_bank] <= 0;
                                complete [head_bank] <= 0;
                            end
                        end
                    endcase
                end
            end
        end
    end
endmodule

`endif

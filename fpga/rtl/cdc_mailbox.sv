// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Coherent clock-domain mailbox
//
// A request toggle announces stable source data to the destination. The source holds its payload
// until the return acknowledgement, so the destination captures a coherent multi-bit value.
// Synchronizing every payload bit independently would not provide this guarantee.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// One outstanding request/reply. Payloads remain held until acknowledged.
// Both sides share the same asynchronous reset; clock stopping is permitted.

module cdc_mailbox # (parameter REQUEST_BITS = 12, REPLY_BITS = 28) (
    input wire reset_n, source_clk, destination_clk,
    input wire send, input wire [REQUEST_BITS - 1: 0] request,
    output reg busy, output reg completed, output reg [REPLY_BITS - 1: 0] reply,
    output wire destination_valid, input wire destination_ready,
    output wire [REQUEST_BITS - 1: 0] destination_request,
    input wire destination_done, input wire [REPLY_BITS - 1: 0] destination_reply
    );
    wire source_reset_n, destination_reset_n;
    reset_release source_reset (.clk (source_clk),.async_reset_n (reset_n),.reset_n (source_reset_n));
    reset_release destination_reset (.clk (destination_clk),.async_reset_n (reset_n),.reset_n (destination_reset_n));
    reg req_toggle, ack_toggle, inflight;
    reg [REQUEST_BITS - 1: 0] req_hold, req_meta, req_sync;
    reg [REPLY_BITS - 1: 0] reply_hold, reply_meta, reply_sync;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] req_seen, ack_seen;
    assign destination_valid = (req_seen [2] != ack_toggle) && ! inflight;
    assign destination_request = req_sync;

    always @ (posedge source_clk or negedge source_reset_n) begin
        if (! source_reset_n) begin
            req_toggle <= 0;
            req_hold <= 0;
            ack_seen <= 0;
            busy <= 0;
            completed <= 0;
            reply <= 0;
            reply_meta <= 0;
            reply_sync <= 0;
        end else begin
            ack_seen <= { ack_seen [1: 0], ack_toggle };
            reply_meta <= reply_hold;
            reply_sync <= reply_meta;
            completed <= 0;
            if (send && ! busy) begin
                req_hold <= request;
                req_toggle <= ! req_toggle;
                busy <= 1;
            end
            if (busy && ack_seen [2] == req_toggle) begin
                reply <= reply_sync;
                completed <= 1;
                busy <= 0;
            end
        end
    end

    always @ (posedge destination_clk or negedge destination_reset_n) begin
        if (! destination_reset_n) begin
            ack_toggle <= 0;
            inflight <= 0;
            req_seen <= 0;
            req_meta <= 0;
            req_sync <= 0;
            reply_hold <= 0;
        end else begin
            req_seen <= { req_seen [1: 0], req_toggle };
            req_meta <= req_hold;
            req_sync <= req_meta;
            if (destination_valid && destination_ready) inflight <= 1;
            if (inflight && destination_done) begin
                reply_hold <= destination_reply;
                ack_toggle <= req_seen [2];
                inflight <= 0;
            end
        end
    end
endmodule

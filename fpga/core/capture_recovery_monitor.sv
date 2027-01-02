// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Bounded capture recovery and diagnostics
//
// Track failed capture episodes separately from individual rejected fields. A transient mode
// change may reject several fields but should count as one episode. Recovery restarts the
// affected capture state after the configured qualification period. Counters remain observable
// so a recurring input problem cannot be hidden by automatic retries.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Observe existing frame-boundary recovery. Never modifies capture or FIFO state.
// An episode starts on the first rejection and ends on an accepted valid END.

module capture_recovery_monitor (
    input wire clk, reset_n, clear,
    input wire [31: 0] rejected_fields,
    input wire valid, ready, input wire [191: 0] packet,
    output reg [31: 0] episodes, recoveries, streak
    );
    reg [31: 0] previous_rejected;
    reg pending;
    wire rejected = rejected_fields != previous_rejected;
    wire good_end = valid && ready && packet [191: 190] == 2 && ! packet [186];

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            previous_rejected <= 0;
            pending <= 0;
            episodes <= 0;
            recoveries <= 0;
            streak <= 0;
        end else begin
            previous_rejected <= rejected_fields;
            if (rejected) begin
                if (! pending && episodes != 32'hffffffff) episodes <= episodes + 1'b1;
                pending <= 1;
                if (streak != 32'hffffffff) streak <= streak + 1'b1;
            end else if (good_end) begin
                if (pending && recoveries != 32'hffffffff) recoveries <= recoveries + 1'b1;
                pending <= 0;
                streak <= 0;
            end
            // The packetizer clears its rejection count on this same edge.
            if (clear) begin
                previous_rejected <= 0;
                pending <= 0;
                episodes <= 0;
                recoveries <= 0;
                streak <= 0;
            end
        end
    end
endmodule

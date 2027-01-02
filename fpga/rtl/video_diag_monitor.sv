// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Diagnostic snapshot collection
//
// Collect status and counters without changing the datapath being observed. A multi-clock
// diagnostic bundle must be transferred coherently before it is rendered; mixing values from
// different updates can mislead debugging.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Observe accepted packets without changing capture, validation or memory ownership.

module video_diag_monitor (
    input wire clk, reset_n, accepted, clear, input wire [191: 0] packet,
    input wire published, memory_fault, output wire [383: 0] status
    );
    reg [31: 0] aw, ah, at, bw, bh, bt, ends, pubs, overs, phases, bads;
    reg [31: 0] begin_tag;
    assign status = { 31'd0, memory_fault, bads, phases, overs, pubs, ends, bt, bh, bw, at, ah, aw };

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            aw <= 0;
            ah <= 0;
            at <= 0;
            bw <= 0;
            bh <= 0;
            bt <= 0;
            ends <= 0;
            pubs <= 0;
            overs <= 0;
            phases <= 0;
            bads <= 0;
            begin_tag <= 0;
        end else begin
            if (published) pubs <= pubs + 1'b1;
            if (accepted) case (packet [191: 190])
                0: begin_tag <= { 8'd0, packet [148: 133], 1'b0, packet [149], packet [150], 2'b00, packet [189: 187] };
                2: begin
                    bw <= aw;
                    bh <= ah;
                    bt <= at;
                    aw <= packet [31: 0];
                    ah <= packet [63: 32];
                    at <= begin_tag | { 24'd0, packet [186], 7'd0 };
                    ends <= ends + 1'b1;
                    if (packet [187] && packet [63: 32] > 512) overs <= overs + 1'b1;
                    if (packet [187] && ! begin_tag [6]) phases <= phases + 1'b1;
                    if (packet [186]) bads <= bads + 1'b1;
                end
                default:;
            endcase
            if (clear) begin
                aw <= 0;
                ah <= 0;
                at <= 0;
                bw <= 0;
                bh <= 0;
                bt <= 0;
                ends <= 0;
                pubs <= 0;
                overs <= 0;
                phases <= 0;
                bads <= 0;
            end
        end
    end
endmodule

// A diagnostic image must start without source sync or frame publication.

module video_diag_clock (
    input wire clk, reset_n, busy, done, fault,
    output reg start, output wire [39: 0] multiplier, output reg run
    );
    reg issued;
    // 148.5 MHz = 50 MHz * 8.91 / 3; rounded M.K32.
    assign multiplier = 40'd38268157993;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            start <= 0;
            issued <= 0;
            run <= 0;
        end
        else begin
            start <= 0;
            if (! issued && ! busy && ! fault) begin
                start <= 1;
                issued <= 1;
            end
            if (done && issued) run <= 1;
            if (fault) run <= 0;
        end
    end
endmodule

// One-second reference measurement; source divider stays running during clear.
// Each observed divider transition represents 128 capture-clock cycles.

module video_capture_clock_monitor # (parameter REF_HZ = 50000000) (
    input wire ref_clk, ref_reset_n, cap_clk, cap_reset_n, vsync_n, clear,
    output reg [31: 0] vs_edges, clock_hz);
    reg [7: 0] divider;

    always @ (posedge cap_clk or negedge cap_reset_n)
    if (! cap_reset_n) divider <= 0;
    else divider <= divider + 1'b1;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] clock_sync, vs_sync;
    reg clock_previous, vs_previous;
    reg [31: 0] elapsed, transitions;
    wire clock_edge = clock_sync [2] != clock_previous;

    always @ (posedge ref_clk or negedge ref_reset_n) begin
        if (! ref_reset_n) begin
            clock_sync <= 0;
            vs_sync <= 7;
            clock_previous <= 0;
            vs_previous <= 1;
            elapsed <= 0;
            transitions <= 0;
            vs_edges <= 0;
            clock_hz <= 0;
        end else begin
            clock_sync <= { clock_sync [1: 0], divider [7] };
            vs_sync <= { vs_sync [1: 0], vsync_n };
            clock_previous <= clock_sync [2];
            vs_previous <= vs_sync [2];
            if (vs_previous && ! vs_sync [2]) vs_edges <= vs_edges + 1'b1;
            if (elapsed == REF_HZ - 1) begin
                elapsed <= 0;
                clock_hz <= (transitions + { 31'd0, clock_edge }) << 7;
                transitions <= 0;
            end else begin
                elapsed <= elapsed + 1'b1;
                if (clock_edge) transitions <= transitions + 1'b1;
            end
            if (clear) begin
                elapsed <= 0;
                transitions <= 0;
                vs_edges <= 0;
                clock_hz <= 0;
            end
        end
    end
endmodule

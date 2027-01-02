// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Coherent display-state publication
//
// Publish display state at the defined boundary and identify changes with a generation. Line
// caches are meaningful only for the generation that produced them. Repeated controls that do
// not change display state should not force a new image upload.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Capture live display registers independently of the HDMI raster. Apply the
// latest complete packets only before row zero. Image writes retain ordered,
// fenced pass-through semantics. No synthetic receiver or publication command.

module isevision_fb_protocol_display_commit (
    input wire clk, reset_n,
    input wire valid, output wire ready, input wire [2: 0] kind, input wire [19: 0] command,
    input wire [16: 0] base, input wire [9: 0] bytes,
    input wire byte_valid, input wire [7: 0] data, output wire byte_ready, input wire ending, good,
    output reg completed, failed, output reg fault,
    input wire request_valid, input wire [9: 0] request, output wire line_allow,
    output wire out_valid, input wire out_ready, output wire [2: 0] out_kind,
    output wire [19: 0] out_command, output wire [16: 0] out_base, output wire [9: 0] out_bytes,
    output wire out_byte_valid, output wire [7: 0] out_data, input wire out_byte_ready,
    output wire out_end, out_good, input wire out_done, out_failed
    );
    localparam IDLE = 0, COLLECT = 1, BYPASS = 2, SELECT = 3, BEGIN_TX = 4, FETCH = 5, EMIT = 6, END_TX = 7, WAIT_ACK = 8;
    reg [3: 0] state;
    reg [2: 0] dirty;
    reg [1: 0] step;
    reg collect_copro, desired_enabled, control_seen;
    reg [19: 0] palette_command, copro_command, control_command, collect_command;
    reg [9: 0] count, index;
    (* ramstyle = "M10K" *) reg [7: 0] palette [0: 1023], copro [0: 511];
    reg [7: 0] palette_read, copro_read;
    wire boundary = request_valid && request [8: 0] == 0;
    wire apply_now = state == IDLE && boundary && (| dirty);
    wire applying = state >= SELECT;
    wire passthrough = state == BYPASS || (state == IDLE && kind == 0);
    wire accept = valid && ready;
    wire [9: 0] expected = collect_copro ? 10'd294: 10'd771;
    wire supported = command [3: 0] == 5 && command [19: 18] == 0 && ! command [11] && ! command [7];
    assign ready = ! fault && state == IDLE && ! apply_now && (kind != 0 || out_ready);
    assign byte_ready = ! fault && (state == COLLECT || (state == BYPASS && out_byte_ready));
    // A row-zero request can arrive while a pass-through row is draining.
    // Hold it across that drain (and packet collection), not just in IDLE.
    assign line_allow = ! fault && ! applying && ! (boundary && ((| dirty) || state == COLLECT));
    assign out_valid = ! fault && ((state == BEGIN_TX) || (state == IDLE && ! apply_now && kind == 0 && valid));
    assign out_kind = passthrough ? kind: step < 2 ? 3'd1: step == 2 ? 3'd2: 3'd3;
    assign out_command = passthrough ? command: step == 0 ? palette_command: step == 1 ? copro_command: control_command;
    assign out_base = passthrough ? base: 17'd0;
    assign out_bytes = passthrough ? bytes: step == 0 ? 10'd771: step == 1 ? 10'd294: 10'd0;
    assign out_byte_valid = ! fault && (state == BYPASS ? byte_valid: state == EMIT);
    assign out_data = state == BYPASS ? data: step == 0 ? palette_read: copro_read;
    assign out_end = ! fault && (state == BYPASS ? ending: state == END_TX);
    assign out_good = state == BYPASS ? good: ! fault;

    always @ (posedge clk) begin
        palette_read <= palette [index];
        copro_read <= copro [index [8: 0]];
        if (state == COLLECT && byte_valid && count < expected && ! fault) begin
            if (collect_copro) copro [count [8: 0]] <= data;
            else palette [count] <= data;
        end
    end

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= IDLE;
            dirty <= 0;
            step <= 0;
            collect_copro <= 0;
            desired_enabled <= 0;
            control_seen <= 0;
            palette_command <= 0;
            copro_command <= 0;
            control_command <= 0;
            collect_command <= 0;
            count <= 0;
            index <= 0;
            completed <= 0;
            failed <= 0;
            fault <= 0;
        end else begin
            completed <= 0;
            failed <= 0;
            if (! fault) case (state)
                IDLE: if (apply_now) begin
                    step <= 0;
                    state <= SELECT;
                end
                else if (accept) case (kind)
                    0: state <= BYPASS;
                    1: begin
                        collect_copro <= command [5];
                        collect_command <= command;
                        count <= 0;
                        state <= COLLECT;
                    end
                    2: begin
                        completed <= 1;
                        if (! supported) begin
                            fault <= 1;
                            failed <= 1;
                        end
                        else begin
                            if (! control_seen || ! desired_enabled || control_command != command) dirty [2] <= 1;
                            control_seen <= 1;
                            desired_enabled <= 1;
                            control_command <= command;
                        end
                    end
                    3: begin
                        completed <= 1;
                        if (control_seen && desired_enabled != control_command [10]) begin
                            desired_enabled <= control_command [10];
                            dirty [2] <= 1;
                        end
                    end
                    default: begin
                        completed <= 1;
                        failed <= 1;
                        fault <= 1;
                    end
                endcase
                COLLECT: begin
                    if (byte_valid) begin
                        if (count >= expected) begin
                            fault <= 1;
                            failed <= 1;
                            completed <= 1;
                        end
                        else count <= count + 1'b1;
                    end
                    if (ending) begin
                        if (! good || byte_valid || count != expected) begin
                            fault <= 1;
                            failed <= 1;
                            completed <= 1;
                        end
                        else begin
                            if (collect_copro) begin
                                copro_command <= collect_command;
                                dirty [1] <= 1;
                            end
                            else begin
                                palette_command <= collect_command;
                                dirty [0] <= 1;
                            end
                            state <= IDLE;
                            completed <= 1;
                        end
                    end
                end
                BYPASS: if (out_done || out_failed) begin
                    completed <= 1;
                    failed <= out_failed;
                    fault <= out_failed;
                    state <= IDLE;
                end
                SELECT: begin
                    if (step < 2) begin
                        if (dirty [step]) state <= BEGIN_TX;
                        else step <= step + 1'b1;
                    end
                    else if (step == 2) begin
                        if (dirty [2] && control_seen) state <= BEGIN_TX;
                        else begin
                            dirty <= 0;
                            state <= IDLE;
                        end
                    end else if (! desired_enabled) state <= BEGIN_TX;
                    else begin
                        dirty <= 0;
                        state <= IDLE;
                    end
                end
                BEGIN_TX: if (out_ready) begin
                    index <= 0;
                    state <= step < 2 ? FETCH: WAIT_ACK;
                end
                FETCH: state <= EMIT;
                EMIT: if (out_byte_ready) begin
                    if (index == (step == 0 ? 10'd770: 10'd293)) state <= END_TX;
                    else begin
                        index <= index + 1'b1;
                        state <= FETCH;
                    end
                end
                END_TX: state <= WAIT_ACK;
                WAIT_ACK: if (out_done || out_failed) begin
                    if (out_failed) begin
                        fault <= 1;
                        failed <= 1;
                    end
                    else if (step == 3) begin
                        dirty <= 0;
                        state <= IDLE;
                    end
                    else begin
                        step <= step + 1'b1;
                        state <= SELECT;
                    end
                end
            endcase
        end
    end
endmodule

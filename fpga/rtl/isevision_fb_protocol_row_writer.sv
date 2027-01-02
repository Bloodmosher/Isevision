// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// DDR row writes and fences
//
// Convert an image-row payload into aligned memory writes with byte enables. Address, byte count
// and completion belong to the same row. The completion fence prevents display logic from
// reading a row whose final beat is still buffered.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

`ifndef ISEVISION_FB_PROTOCOL_ROW_WRITER_SV
`define ISEVISION_FB_PROTOCOL_ROW_WRITER_SV
// Validated variable-length row -> all selected component/bank segments.
// A row is buffered once and replayed to every enabled segment. Completion
// follows the final accepted write; the caller must fence DDR before publication.

module isevision_fb_protocol_row_writer # (parameter MAX_ROW_BYTES = 384) (
    input wire clk, reset_n, clear, row_start,
    input wire [19: 0] command, input wire [16: 0] row_base, input wire [8: 0] row_bytes,
    output wire row_ready, input wire byte_valid, input wire [7: 0] data,
    output wire byte_ready, input wire row_end, row_good,
    output wire write_valid, input wire write_ready,
    output wire [20: 0] write_address, output reg [127: 0] write_data,
    output reg [15: 0] write_byteenable,
    output reg row_done, row_rejected, output reg [31: 0] rejected_rows
    );
    localparam IDLE = 0, COLLECT = 1, BUILD = 2, SEND = 3;
    reg [1: 0] state;
    reg [7: 0] buffer [0: MAX_ROW_BYTES - 1];
    reg [9: 0] count;
    reg [8: 0] cursor, length;
    reg bad, field_bit;
    reg [5: 0] pending;
    reg [3: 0] segment;
    reg [16: 0] base, position;
    reg [20: 0] beat_address;

    function [5: 0] lowest (input [5: 0] m);
        begin
            lowest = m & (~ m + 6'd1);
        end
    endfunction

    function [3: 0] segment_for (input [5: 0] m, input f);
        reg [3: 0] s;
        begin
            case (lowest (m))
                1: s = 0;
                2: s = 6;
                4: s = 1;
                8: s = 7;
                16: s = 2;
                32: s = 8;
                default: s = 0;
            endcase
            segment_for = s + (f ? 4'd3: 4'd0);
        end
    endfunction
    wire [5: 0] enables = command [17: 12];
    wire supported = command [3: 0] == 5 && ! command [18] && ! command [11] && enables != 0 &&
    row_bytes != 0 && row_bytes <= MAX_ROW_BYTES;
    assign row_ready = state == IDLE && reset_n && ! clear;
    assign byte_ready = state == COLLECT && reset_n && ! clear;
    assign write_valid = state == SEND && reset_n && ! clear;
    assign write_address = beat_address;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= IDLE;
            count <= 0;
            cursor <= 0;
            length <= 0;
            bad <= 0;
            field_bit <= 0;
            pending <= 0;
            segment <= 0;
            base <= 0;
            position <= 0;
            beat_address <= 0;
            write_data <= 0;
            write_byteenable <= 0;
            row_done <= 0;
            row_rejected <= 0;
            rejected_rows <= 0;
        end else if (clear) begin
            state <= IDLE;
            count <= 0;
            cursor <= 0;
            bad <= 0;
            pending <= 0;
            write_byteenable <= 0;
            row_done <= 0;
            row_rejected <= 0;
            rejected_rows <= 0;
        end else begin
            row_done <= 0;
            row_rejected <= 0;
            case (state)
                IDLE: if (row_start) begin
                    state <= COLLECT;
                    count <= 0;
                    bad <= ! supported || byte_valid || row_end;
                    segment <= segment_for (enables, command [8]);
                    pending <= enables & ~ lowest (enables);
                    field_bit <= command [8];
                    base <= row_base;
                    length <= row_bytes;
                end
                COLLECT: begin
                    if (row_start) bad <= 1;
                    if (byte_valid) begin
                        if (count < MAX_ROW_BYTES) buffer [count] <= data;
                        if (count >= length) bad <= 1;
                        if (count < 1023) count <= count + 1'b1;
                    end
                    if (row_end) begin
                        if (row_good && ! bad && ! row_start && count == { 1'b0, length } && ! byte_valid) begin
                            state <= BUILD;
                            cursor <= 0;
                            position <= base;
                            write_data <= 0;
                            write_byteenable <= 0;
                            beat_address <= { segment, base [16: 4], 4'b0 };
                        end else begin
                            state <= IDLE;
                            row_rejected <= 1;
                            rejected_rows <= rejected_rows + 1'b1;
                        end
                    end
                end
                BUILD: begin
                    write_data [position [3: 0] * 8 +: 8] <= buffer [cursor];
                    write_byteenable [position [3: 0]] <= 1;
                    if (position [3: 0] == 15 || cursor == length - 1'b1) state <= SEND;
                    else begin
                        position <= position + 1'b1;
                        cursor <= cursor + 1'b1;
                    end
                end
                SEND: if (write_ready) begin
                    if (cursor == length - 1'b1) begin
                        if (pending == 0) begin
                            state <= IDLE;
                            row_done <= 1;
                        end
                        else begin
                            segment <= segment_for (pending, field_bit);
                            pending <= pending & ~ lowest (pending);
                            cursor <= 0;
                            position <= base;
                            write_data <= 0;
                            write_byteenable <= 0;
                            beat_address <= { segment_for (pending, field_bit), base [16: 4], 4'b0 };
                            state <= BUILD;
                        end
                    end else begin
                        position <= position + 1'b1;
                        cursor <= cursor + 1'b1;
                        beat_address <= { segment, ((position + 17'd1) & 17'h1fff0) };
                        write_data <= 0;
                        write_byteenable <= 0;
                        state <= BUILD;
                    end
                end
            endcase
        end
    end
endmodule
`endif

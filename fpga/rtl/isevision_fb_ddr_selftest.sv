// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Framebuffer memory initialization
//
// Despite its historical selftest name, this instance is still active in the release. It
// initializes the framebuffer aperture and reports completion before live transactions are
// admitted. Removing it as an apparently unused test would change startup behavior.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Destructive test ONLY of reserved Isevision framebuffer memory [33000000,33180000).
// Writes full pattern, verifies, writes alternating inverted bytes, verifies.
// Runs once after memory_ready; no live Amiga upload can initiate these writes.

module isevision_fb_ddr_selftest # (parameter integer DISPLAY_PATTERN = 0, WORDS = 98304) (
    input wire clk, reset_n, memory_ready,
    output wire cmd_valid, cmd_write, output wire [31: 0] cmd_address, output wire [8: 0] cmd_beats,
    input wire cmd_ready, done, error,
    output wire [127: 0] write_data, output wire [15: 0] write_byteenable,
    output wire write_valid, input wire write_ready,
    input wire [127: 0] read_data, input wire read_valid, output wire read_ready,
    output wire [255: 0] status
    );
    localparam START = 0, COMMAND = 1, WRITE = 2, READ = 3, WAIT_DONE = 4, FINISHED = 5;
    reg [2: 0] state;
    reg [1: 0] phase;
    reg [16: 0] base_word;
    reg [5: 0] beat;
    reg [31: 0] errors, first_bad, expected_low, actual_low, verified;
    reg failed;
    wire [31: 0] word_index = { 15'd0, base_word } + { 26'd0, beat };

    function automatic [127: 0] pattern (input [31: 0] i);
        reg [16: 0] offset;
        reg [7: 0] value;
        integer lane;
        begin
            pattern = { i ^ 32'ha53cc35a, i + 32'h10203040, ~ i, i };
            if (DISPLAY_PATTERN) for (lane = 0; lane < 16; lane = lane + 1) begin
                offset = { i [12: 0], 4'd0 } + lane;
                case (i [16: 13])
                    0, 3, 6, 9: value = offset [7: 0];
                    1, 4, 7, 10: value = offset [15: 8];
                    2: value = 8'h40;
                    5: value = 8'h80;
                    8: value = 8'hc0;
                    default: value = 8'hff;
                endcase
                pattern [lane * 8 +: 8] = value;
            end
        end
    endfunction
    wire [127: 0] raw_pattern = pattern (word_index);
    wire [127: 0] expected = phase [1] ? (raw_pattern ^ 128'hff00ff00ff00ff00ff00ff00ff00ff00): raw_pattern;
    assign cmd_valid = state == COMMAND;
    assign cmd_write = ! phase [0];
    assign cmd_address = 32'h33000000 + { 11'd0, base_word, 4'd0 };
    assign cmd_beats = 9'd32;
    assign write_valid = state == WRITE;
    assign write_data = phase [1] ? ~ raw_pattern: raw_pattern;
    assign write_byteenable = phase [1] ? 16'haaaa: 16'hffff;
    assign read_ready = state == READ;
    assign status = { actual_low, expected_low, first_bad, verified, errors, { 11'd0, base_word, 4'b0 }, { 30'd0, phase },
    28'd0, (state == FINISHED && ! failed), (state == FINISHED), failed, (state != START && state != FINISHED) };

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= START;
            phase <= 0;
            base_word <= 0;
            beat <= 0;
            errors <= 0;
            first_bad <= 0;
            expected_low <= 0;
            actual_low <= 0;
            verified <= 0;
            failed <= 0;
        end
        else begin
            if (state == START && memory_ready) state <= COMMAND;
            if (state == COMMAND && cmd_ready) begin
                beat <= 0;
                state <= phase [0] ? READ: WRITE;
            end
            if (state == WRITE && write_valid && write_ready) begin
                if (beat == 31) state <= WAIT_DONE;
                else beat <= beat + 1'b1;
            end
            if (state == READ && read_valid) begin
                verified <= verified + 1'b1;
                if (read_data !== expected) begin
                    failed <= 1;
                    errors <= errors + 1'b1;
                    if (! failed) begin
                        first_bad <= 32'h33000000 + (word_index << 4);
                        expected_low <= expected [31: 0];
                        actual_low <= read_data [31: 0];
                    end
                end
                if (beat == 31) state <= WAIT_DONE;
                else beat <= beat + 1'b1;
            end
            // done is a completion pulse after the last beat, not an early acknowledgement.
            if ((state == READ || state == WRITE || state == WAIT_DONE) && done) begin
                if (error) begin
                    failed <= 1;
                    errors <= errors + 1'b1;
                    state <= FINISHED;
                end
                else if (base_word + 32 >= WORDS) begin
                    base_word <= 0;
                    if (phase == 3 || (DISPLAY_PATTERN && phase == 1)) state <= FINISHED;
                    else begin
                        phase <= phase + 1'b1;
                        state <= COMMAND;
                    end
                end else begin
                    base_word <= base_word + 17'd32;
                    state <= COMMAND;
                end
            end
        end
    end
endmodule

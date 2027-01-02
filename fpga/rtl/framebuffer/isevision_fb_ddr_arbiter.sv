// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Shared DDR arbitration
//
// Serialize Amiga-video and framebuffer commands onto the memory interface. Keep each burst
// owned by its selected requester until completion; do not switch write-data or response routing
// halfway through a command. Backpressure is propagated to the correct client.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Two command clients, one existing hps_memory_port. All ports use mem_clk.
// Client 0: native video. Client 1: Isevision framebuffer. Ownership lasts through done, including
// all read drainage; responses cannot cross clients. Up to 3 video bursts then
// one Isevision framebuffer burst if both remain pending. Isevision framebuffer is capped at 32 beats (512 bytes).

module isevision_fb_ddr_arbiter # (parameter [31: 0] VIDEO_LIMIT = 32'h33000000) (
    input wire clk, reset_n,
    input wire [1: 0] c_valid, c_write, output wire [1: 0] c_ready, c_done, c_error,
    input wire [63: 0] c_address, input wire [17: 0] c_beats,
    input wire [255: 0] c_wdata, input wire [31: 0] c_mask,
    input wire [1: 0] c_wvalid, output wire [1: 0] c_wready,
    output wire [255: 0] c_rdata, output wire [1: 0] c_rvalid, input wire [1: 0] c_rready,
    output wire cmd_valid, cmd_write, output wire [31: 0] cmd_address, output wire [8: 0] cmd_beats,
    input wire cmd_ready, done, error,
    output wire [127: 0] write_data, output wire [15: 0] write_byteenable,
    output wire write_valid, input wire write_ready,
    input wire [127: 0] read_data, input wire read_valid, output wire read_ready,
    output reg [31: 0] video_commands, isevision_fb_commands, rejected_commands
    );
    localparam IDLE = 0, ISSUE = 1, ACTIVE = 2, REJECT = 3;
    reg [1: 0] state, quota;
    reg owner, wr, legal;
    reg [31: 0] address;
    reg [8: 0] beats;
    wire choice = c_valid [1] && (! c_valid [0] || quota == 3);
    wire [31: 0] candidate_address = c_address [choice * 32 +: 32];
    wire [8: 0] candidate_beats = c_beats [choice * 9 +: 9];
    // Check each bounded aperture before arbitration. The selected valid signal
    // must not feed a 32-bit address mux, adder and range comparison in one cycle.
    wire [32: 0] end0 = { 1'b0, c_address [31: 0] } + { 20'd0, c_beats [8: 0], 4'd0 };
    wire [32: 0] end1 = { 1'b0, c_address [63: 32] } + { 20'd0, c_beats [17: 9], 4'd0 };
    wire legal0 = c_address [3: 0] == 0 && c_beats [8: 0] != 0 && c_beats [8: 0] <= 256 &&
    c_address [31: 0] >= 32'h30000000 && end0 <= { 1'b0, VIDEO_LIMIT };
    wire legal1 = c_address [35: 32] == 0 && c_beats [17: 9] != 0 && c_beats [17: 9] <= 32 &&
    c_address [63: 32] >= 32'h33000000 && end1 <= 33'h033180000;
    wire candidate_legal = choice ? legal1: legal0;
    assign cmd_valid = state == ISSUE && legal;
    assign cmd_write = wr;
    assign cmd_address = address;
    assign cmd_beats = beats;
    assign c_ready = (state == ISSUE && (legal ? cmd_ready: 1'b1)) ? (owner ? 2'b10: 2'b01): 2'b00;
    assign c_done = ((state == ACTIVE && done) || state == REJECT) ? (owner ? 2'b10: 2'b01): 2'b00;
    assign c_error = ((state == ACTIVE && done && error) || state == REJECT) ? (owner ? 2'b10: 2'b01): 2'b00;
    assign write_data = c_wdata [owner * 128 +: 128];
    assign write_byteenable = c_mask [owner * 16 +: 16];
    assign write_valid = state == ACTIVE && wr && c_wvalid [owner];
    assign c_wready = state == ACTIVE && wr && write_ready ? (owner ? 2'b10: 2'b01): 2'b00;
    assign c_rdata = { read_data, read_data };
    assign c_rvalid = state == ACTIVE && ! wr && read_valid ? (owner ? 2'b10: 2'b01): 2'b00;
    assign read_ready = state == ACTIVE && ! wr && c_rready [owner];

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= IDLE;
            quota <= 0;
            owner <= 0;
            wr <= 0;
            address <= 0;
            beats <= 0;
            legal <= 0;
            video_commands <= 0;
            isevision_fb_commands <= 0;
            rejected_commands <= 0;
        end
        else case (state)
            IDLE: if (| c_valid) begin
                owner <= choice;
                wr <= c_write [choice];
                address <= candidate_address;
                beats <= candidate_beats;
                legal <= candidate_legal;
                state <= ISSUE;
            end
            ISSUE: if (! legal || cmd_ready) begin
                if (owner) begin
                    isevision_fb_commands <= isevision_fb_commands + 1'b1;
                    quota <= 0;
                end
                else begin
                    video_commands <= video_commands + 1'b1;
                    if (c_valid [1] && quota < 3) quota <= quota + 1'b1;
                    else if (! c_valid [1]) quota <= 0;
                end
                if (legal) state <= ACTIVE;
                else begin
                    state <= REJECT;
                    rejected_commands <= rejected_commands + 1'b1;
                end
            end
            ACTIVE: if (done) state <= IDLE;
            REJECT: state <= IDLE;
        endcase
    end
endmodule

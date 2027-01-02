// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// HPS DDR interface adapter
//
// Bridge the internal memory command contract to the HPS SDRAM port. Address units, burst length
// and byte enables must stay consistent across the boundary. Backpressure and response latency
// cannot be assumed to be constant.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Terasic DDR3_RTL exports 128-bit WORD addresses, not byte addresses.
// Reject whole commands outside the reserved 32 MiB aperture before issuing.
// memory_ready gates new commands only: accepted bursts always drain.

module hps_memory_port # (
    parameter [31: 0] BASE = 32'h30000000, LIMIT = 32'h32000000
    ) (
    input wire clk, reset_n, memory_ready,
    input wire cmd_valid, cmd_write,
    input wire [31: 0] cmd_address,
    input wire [8: 0] cmd_beats,
    output wire cmd_ready, done, error,
    input wire [127: 0] write_data,
    input wire [15: 0] write_byteenable,
    input wire write_valid, output wire write_ready,
    output wire [127: 0] read_data, output wire read_valid, input wire read_ready,
    output wire [25: 0] av_address, output wire [8: 0] av_burstcount,
    output wire [127: 0] av_writedata, output wire [15: 0] av_byteenable,
    output wire av_read, av_write, input wire av_waitrequest,
    input wire [127: 0] av_readdata, input wire av_readdatavalid
    );
    wire [32: 0] end_address = { 1'b0, cmd_address } + { 20'b0, cmd_beats, 4'b0 };
    wire legal = (cmd_address [3: 0] == 0) && (cmd_beats != 0) && (cmd_beats <= 256)
    && (cmd_address >= BASE) && (end_address <= { 1'b0, LIMIT })
    && (end_address <= 33'h040000000);
    wire [31: 0] byte_address;
    wire inner_ready, inner_done, inner_error;
    reg rejected;
    assign cmd_ready = inner_ready && ! rejected;
    assign done = inner_done || rejected;
    assign error = inner_error || rejected;
    assign av_address = byte_address [29: 4];

    always @ (posedge clk or negedge reset_n)
    if (! reset_n) rejected <= 0;
    else rejected <= cmd_valid && cmd_ready && ! legal;
    avalon_burst_master master (
    .clk,.reset_n,.memory_ready,
    .cmd_valid (cmd_valid && legal && ! rejected),.cmd_write,.cmd_address,.cmd_beats,
    .cmd_ready (inner_ready),.done (inner_done),.error (inner_error),
    .write_data,.write_byteenable,.write_valid,.write_ready,
    .read_data,.read_valid,.read_ready,
    .av_address (byte_address),.av_burstcount,.av_writedata,.av_byteenable,
    .av_read,.av_write,.av_waitrequest,.av_readdata,.av_readdatavalid);
endmodule

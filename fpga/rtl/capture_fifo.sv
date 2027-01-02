// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Capture-to-memory queue
//
// Buffer the capture stream across clock domains using the vendor FIFO primitive. Full and empty
// protect producer/consumer ownership; ignoring either can corrupt frame boundaries even when
// most pixels look correct.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Intel dual-clock FIFO provides pointer synchronization and block RAM.

module capture_fifo (
    input wire reset_n, write_clk, read_clk,
    input wire [191: 0] write_data, input wire write_valid, output wire write_ready,
    output wire [191: 0] read_data, output wire read_valid, input wire read_ready
    );
    wire full, empty;
    assign write_ready = ! full;
    assign read_valid = ! empty;
    dcfifo # (.intended_device_family ("Cyclone V"),
    .lpm_width (192),.lpm_numwords (1024),.lpm_widthu (10),.lpm_showahead ("ON"),
    .overflow_checking ("ON"),.underflow_checking ("ON"),
    .rdsync_delaypipe (4),.wrsync_delaypipe (4),
    .read_aclr_synch ("ON"),.write_aclr_synch ("ON"),.use_eab ("ON")) fifo (
    .aclr (! reset_n),.wrclk (write_clk),.rdclk (read_clk),
    .data (write_data),.wrreq (write_valid && ! full),.wrfull (full),
    .q (read_data),.rdreq (read_ready && ! empty),.rdempty (empty));
endmodule

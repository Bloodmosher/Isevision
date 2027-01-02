// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Boot-service readiness crossing
//
// Synchronize HPS-provided readiness and diagnostic controls into the FPGA reference domain. DDR
// accesses must wait for the boot service to enable the memory interface; FPGA configuration
// alone does not establish that permission.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Firmware raises ready only after configuring the FPGA and enabling DDR access.
// No timer or board switch is used as evidence of memory readiness.

module video_boot_control (
    input wire clk, reset_n, ready_async, bars_async,
    output wire memory_ready, test_bars
    );
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] ready_sync, bars_sync;

    always @ (posedge clk or negedge reset_n)
    if (! reset_n) begin
        ready_sync <= 0;
        bars_sync <= 0;
    end
    else begin
        ready_sync <= { ready_sync [1: 0], ready_async };
        bars_sync <= { bars_sync [1: 0], bars_async };
    end
    assign memory_ready = ready_sync [2];
    assign test_bars = bars_sync [2];
endmodule

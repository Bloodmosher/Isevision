// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Synchronous reset release
//
// Reset assertion is asynchronous so a stopped clock cannot prevent shutdown. Deassertion shifts
// through the local clock domain before downstream logic is released. Each clock domain needs
// its own release chain.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Asynchronous assertion, three-clock synchronous release.

module reset_release (input wire clk, async_reset_n, output wire reset_n);
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] stages;

    always @ (posedge clk or negedge async_reset_n)
    if (! async_reset_n) stages <= 0;
    else stages <= { stages [1: 0], 1'b1 };
    assign reset_n = stages [2];
endmodule

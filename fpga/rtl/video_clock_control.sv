// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Safe output clock selection
//
// Coordinate reset and clock gating when changing HDMI output clocks. A gate may switch only at
// the safe phase of its clock. The output must not briefly combine two independently running
// clocks during a mode transition.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Mute, disable the clock gate, change selection, then restart.
// Both PLLs run continuously. Mailbox state is preserved across mode changes.

module video_clock_control # (parameter FLAGS_WIDTH = 3, OUTPUT_SELECT = 0) (
    input wire clk, reset_n, plls_locked, mode_locked,
    input wire [FLAGS_WIDTH - 1: 0] mode_flags,
    output reg clock_enable, select_ntsc, ready, output reg [FLAGS_WIDTH - 1: 0] active_flags
    );
    localparam MUTE = 0, GATE = 1, SELECT = 2, SETTLE = 3, RUN = 4;
    reg [2: 0] state;
    reg [4: 0] count;
    reg [FLAGS_WIDTH - 1: 0] target;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= MUTE;
            count <= 0;
            target <= 3'b100;
            active_flags <= 3'b100;
            clock_enable <= 1;
            select_ntsc <= 0;
            ready <= 0;
        end
        else begin
            case (state)
                MUTE: begin
                    ready <= 0;
                    if (count == 15) begin
                        count <= 0;
                        clock_enable <= 0;
                        state <= GATE;
                    end else count <= count + 1'b1;
                end
                GATE: if (count == 15) begin
                    count <= 0;
                    target <= mode_locked ? mode_flags: active_flags;
                    select_ntsc <= OUTPUT_SELECT ? (mode_locked ? mode_flags [FLAGS_WIDTH - 1]: active_flags [FLAGS_WIDTH - 1]): mode_locked ? (! mode_flags [2] && ! mode_flags [1]): (! active_flags [2] && ! active_flags [1]);
                    state <= SELECT;
                end else count <= count + 1'b1;
                SELECT: if (count == 15 && plls_locked) begin
                    count <= 0;
                    active_flags <= target;
                    clock_enable <= 1;
                    state <= SETTLE;
                end
                else if (count != 15) count <= count + 1'b1;
                SETTLE: if (count == 15) begin
                    count <= 0;
                    ready <= 1;
                    state <= RUN;
                end else count <= count + 1'b1;
                RUN: if (! plls_locked || (mode_locked && mode_flags != active_flags)) begin
                    ready <= 0;
                    count <= 0;
                    state <= MUTE;
                end
                default: state <= MUTE;
            endcase
        end
    end
endmodule

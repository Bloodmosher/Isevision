// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// PLL reconfiguration transaction
//
// Serialize the requested divider/frequency update through the PLL reconfiguration interface.
// Busy and completion protect the multi-step programming sequence from being overwritten by a
// newer measurement.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Avalon transactions are held until accepted. No HPS/software dependency.
// N=1, C=3 and 32 fractional bits are fixed at PLL generation.

module video_pll_programmer # (parameter TIMEOUT_CYCLES = 5000000) (
    input wire clk, reset_n, start, input wire [39: 0] multiplier,
    output wire busy, output reg done, fault,
    output reg mgmt_read, mgmt_write, output reg [5: 0] mgmt_address,
    output reg [31: 0] mgmt_writedata, input wire [31: 0] mgmt_readdata,
    input wire mgmt_waitrequest
    );
    localparam IDLE = 0, MODE = 1, M = 2, K = 3, GO = 4, GAP = 5, POLL = 6, FAILED = 7;
    reg [2: 0] state, next_state;
    reg [31: 0] timer;
    reg [39: 0] target;
    reg [7: 0] current_m;
    reg [4: 0] gap;
    wire [7: 0] low_count = target [39: 32] >> 1;
    wire [7: 0] high_count = low_count + { 7'd0, target [32] };
    assign busy = state != IDLE;

    always @ * begin
        mgmt_read = 0;
        mgmt_write = 0;
        mgmt_address = 0;
        mgmt_writedata = 0;
        case (state)
            MODE: begin
                mgmt_write = 1;
                mgmt_writedata = 1;
            end
            M: begin
                mgmt_write = 1;
                mgmt_address = 4;
                mgmt_writedata = { 14'd0, target [32], 1'b0, high_count, low_count };
            end
            K: begin
                mgmt_write = 1;
                mgmt_address = 7;
                mgmt_writedata = target [31: 0];
            end
            GO: begin
                mgmt_write = 1;
                mgmt_address = 2;
                mgmt_writedata = 1;
            end
            POLL: begin
                mgmt_read = 1;
                mgmt_address = 1;
            end
            default: begin
            end
        endcase
    end

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= IDLE;
            next_state <= IDLE;
            timer <= 0;
            target <= 0;
            current_m <= 9;
            gap <= 0;
            done <= 0;
            fault <= 0;
        end
        else begin
            done <= 0;
            if (state == IDLE) begin
                timer <= 0;
                if (start) begin
                    target <= multiplier;
                    state <= MODE;
                end
            end else if (state != FAILED) begin
                timer <= timer + 1'b1;
                if (timer == TIMEOUT_CYCLES - 1) begin
                    fault <= 1;
                    state <= FAILED;
                end
                else case (state)
                    MODE: if (! mgmt_waitrequest) begin
                        state <= GAP;
                        gap <= 0;
                        next_state <= target [39: 32] == current_m ? K: M;
                    end
                    M: if (! mgmt_waitrequest) begin
                        state <= GAP;
                        gap <= 0;
                        next_state <= K;
                    end
                    K: if (! mgmt_waitrequest) begin
                        state <= GAP;
                        gap <= 0;
                        next_state <= GO;
                    end
                    GO: if (! mgmt_waitrequest) begin
                        state <= GAP;
                        gap <= 0;
                        next_state <= POLL;
                    end
                    GAP: if (gap == 15) state <= next_state;
                    else gap <= gap + 1'b1;
                    POLL: if (! mgmt_waitrequest) begin
                        if (mgmt_readdata [0]) begin
                            state <= IDLE;
                            done <= 1;
                            current_m <= target [39: 32];
                        end
                        else begin
                            state <= GAP;
                            gap <= 0;
                            next_state <= POLL;
                        end
                    end
                    default: state <= FAILED;
                endcase
            end
        end
    end
endmodule

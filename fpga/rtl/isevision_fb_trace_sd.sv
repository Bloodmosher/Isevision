// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Diagnostic trace export
//
// Expose diagnostic trace words through the existing HPS service handshake. This is a retained
// diagnostic facility, not an independent test build. Request, busy, status and acknowledgement
// determine when ownership returns to normal settings traffic.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Ref50-domain stop-and-wait stream to resident U-Boot, no DDR bridge changes.
// Each 16-bit payload stays fixed until the helper acknowledges its sequence bit.

module isevision_fb_trace_sd # (parameter TIMEOUT_CYCLES = 3000000000) (
    input wire clk, reset_n, request, allowed, input wire [31: 0] gpo,
    output reg busy, output reg [3: 0] status, output reg [31: 0] gpi,
    output reg read_send, output reg [11: 0] read_address,
    input wire read_busy, read_completed, input wire [31: 0] read_data);
    (* preserve, altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED; -name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [31: 0] gp_meta, gp_sync;
    reg [3: 0] state;
    reg [31: 0] word_data, timer;
    reg half, sequence_bit;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            gp_meta <= 0;
            gp_sync <= 0;
            busy <= 0;
            status <= 0;
            gpi <= 32'ha44b0000;
            state <= 0;
            read_send <= 0;
            read_address <= 0;
            word_data <= 0;
            timer <= 0;
            half <= 0;
            sequence_bit <= 0;
        end
        else begin
            gp_meta <= gpo;
            gp_sync <= gp_meta;
            read_send <= 0;
            if (busy) begin
                if (timer < TIMEOUT_CYCLES - 1) timer <= timer + 1'b1;
                else status <= 8;
                // Keep ownership: never retry or rearm an uncertain transfer.
            end
            case (state)
                0: if (request && allowed) begin
                    if (! gp_sync [19] || ! gp_sync [2] || gp_sync [3] || gp_sync [20]) status <= 7;
                    else begin
                        busy <= 1;
                        status <= 1;
                        timer <= 0;
                        read_address <= 0;
                        state <= 1;
                    end
                end
                1: if (! read_busy) begin
                    read_send <= 1;
                    state <= 2;
                end
                2: if (read_completed) begin
                    word_data <= read_data;
                    timer <= 0;
                    if (read_address == 0) begin
                        if (read_data != 32'h4f505354) begin
                            status <= 9;
                            busy <= 0;
                            state <= 0;
                        end
                        else begin
                            gpi <= 32'ha44c0000;
                            state <= 3;
                        end
                    end else state <= 4;
                end
                3: if (gp_sync [20]) begin
                    sequence_bit <= 0;
                    half <= 0;
                    state <= 4;
                    timer <= 0;
                end
                4: begin
                    gpi <= { half ? word_data [31: 16]: word_data [15: 0], 15'h6980, sequence_bit };
                    state <= 5;
                end
                5: if (gp_sync [20] == sequence_bit) begin
                    timer <= 0;
                    sequence_bit <= ! sequence_bit;
                    if (! half) begin
                        half <= 1;
                        state <= 4;
                    end
                    else if (read_address == 2063) begin
                        gpi <= 32'ha44c0001;
                        state <= 6;
                    end
                    else begin
                        half <= 0;
                        read_address <= read_address + 1'b1;
                        state <= 1;
                    end
                end
                6: if (gp_sync [3]) begin
                    status <= gp_sync [7: 4];
                    gpi <= 32'ha44b0000;
                    state <= 7;
                    timer <= 0;
                end
                7: if (! gp_sync [3] && ! gp_sync [20]) begin
                    busy <= 0;
                    state <= 0;
                end
            endcase
            // Explicit helper failure can terminate a partially transferred stream.
            if (state >= 3 && state <= 6 && gp_sync [3]) begin
                status <= gp_sync [7: 4];
                gpi <= 32'ha44b0000;
                state <= 7;
                timer <= 0;
            end
        end
    end
endmodule

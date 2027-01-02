// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Persistent settings service handshake
//
// Exchange menu settings with the resident HPS boot service. Load/save requests and
// acknowledgements use the established GPI/GPO layout. Preserve the capability/version bits so
// incompatible firmware is not mistaken for a successful settings transaction.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Four-phase request/ack handshake over the existing FPGA Manager GP wires.
// HPS holds response/data until request clears; no framebuffer or bridge changes.

module video_settings_link # (parameter BLOOM_SETTINGS = 0, parameter TIMEOUT_CYCLES = 1500000000,
    parameter AUTO_LOAD = 1, parameter EXTENDED = 0, parameter SPLASH_SETTINGS = 0, parameter STARTUP_WAIT_CYCLES = 100000000) (
    input wire clk, reset_n, input wire [31: 0] gpo,
    input wire load_request, save_request, input wire [8 + (BLOOM_SETTINGS ? 5: 0): 0] settings,
    output wire [31: 0] gpi, output wire busy, output reg [3: 0] status,
    output reg startup_complete, output reg apply_settings, output reg [8 + (BLOOM_SETTINGS ? 5: 0): 0] loaded_settings);
    (* preserve, altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED; -name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [31: 0] gp_meta, gp_sync;
    reg [1: 0] command, pending_command;
    reg [2: 0] state;
    reg [8 + (BLOOM_SETTINGS ? 5: 0): 0] payload;
    reg [30: 0] timer;
    reg startup_attempted;
    reg [30: 0] startup_wait;
    wire compatible = gp_sync [2] && (! EXTENDED || gp_sync [16]) && (! SPLASH_SETTINGS || gp_sync [18]) && (! BLOOM_SETTINGS || gp_sync [21]);
    assign busy = state != 0;
    // Keep the original boot signature until firmware arms DDR.
    assign gpi = gp_sync [0] ? { 16'ha44b, (BLOOM_SETTINGS ? payload [13: 9]: 5'd0), (SPLASH_SETTINGS && payload [8]), command, payload [7: 0] }: 32'h41344b56;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            gp_meta <= 0;
            gp_sync <= 0;
            state <= 0;
            command <= 0;
            pending_command <= 0;
            payload <= 0;
            startup_complete <= ! AUTO_LOAD;
            startup_wait <= 0;
            startup_attempted <= 0;
            status <= 0;
            timer <= 0;
            apply_settings <= 0;
            loaded_settings <= 0;
        end
        else begin
            gp_meta <= gpo;
            gp_sync <= gp_meta;
            apply_settings <= 0;
            // Resolve defaults if no compatible helper appears; never flash a saved-Off logo.
            if (! startup_complete && ! startup_attempted && gp_sync [0] && ! compatible) begin
                if (startup_wait == STARTUP_WAIT_CYCLES - 1) begin
                    startup_complete <= 1;
                    startup_attempted <= 1;
                end
                else startup_wait <= startup_wait + 1'b1;
            end
            case (state)
                0: if (AUTO_LOAD && ! startup_attempted && gp_sync [0] && compatible && ! gp_sync [3]) begin
                    // Exactly one read per FPGA reset. Failure preserves defaults; no auto-save.
                    startup_attempted <= 1;
                    pending_command <= 2'd1;
                    payload <= settings;
                    state <= 4;
                    timer <= 0;
                    status <= 1;
                end else if (load_request || save_request) begin
                    if (! compatible || gp_sync [3]) status <= 7;
                    // service unavailable
                    else begin
                        pending_command <= save_request ? 2: 1;
                        payload <= settings;
                        state <= 4;
                        timer <= 0;
                        status <= 1;
                    end
                end
                4: begin
                    command <= pending_command;
                    state <= 1;
                end
                // payload precedes request by a clock
                1: begin
                    // Payload has a settling cycle after synchronized ACK before consumption.
                    if (gp_sync [3]) state <= 2;
                    else if (timer < TIMEOUT_CYCLES - 1) timer <= timer + 1'b1;
                    else begin
                        status <= 8;
                        startup_complete <= 1;
                    end
                    // leave request held; never retry an uncertain write
                end
                2: begin
                    status <= gp_sync [7: 4];
                    startup_complete <= 1;
                    if (command == 1 && gp_sync [7: 4] == 2) begin
                        loaded_settings <= BLOOM_SETTINGS ? { gp_sync [26: 22], gp_sync [17], gp_sync [15: 8] }: { 5'd0, SPLASH_SETTINGS && gp_sync [17], gp_sync [15: 8] };
                        apply_settings <= 1;
                    end
                    command <= 0;
                    state <= 3;
                end
                3: if (! gp_sync [3]) state <= 0;
            endcase
        end
    end
endmodule

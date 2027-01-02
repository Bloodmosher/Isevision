// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Automatic video-interface selection
//
// Observe clock activity before choosing the native AGA or legacy CDAC frontend. Qualification
// rejects absent or briefly toggling clocks. Once ready is asserted the choice remains frozen
// until reset, preventing a transient clock dropout from switching the entire capture path. This
// detects the electrical interface, not an exact motherboard model.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// UNI1: qualify a video-slot clock, not a software chipset identity.
// Selection is frozen until FPGA reset. Never switch clocks during live capture.

module universal_detect # (parameter WINDOW = 50000, SETTLE_WINDOWS = 250,
    C280_MIN = 6600, C280_MAX = 7600, CDAC_MIN = 13000, CDAC_MAX = 15000) (
    input wire clk, reset_n, c280_in, cdac_in, output reg ready, aga);
    // Free-running observation divider. Its phase is irrelevant to frequency
    // measurement; FPGA power-up initializes it. No reference-domain reset
    // crosses into the potentially absent C280 domain.
    reg [2: 0] divider = 3'b000;

    always @ (posedge c280_in) divider <= divider + 1'b1;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] clock_sync, cdac_sync;
    reg old_clock, old_cdac;
    reg [31: 0] ticks, clock_edges, cdac_edges, windows;
    reg [3: 0] good_aga, good_legacy;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            clock_sync <= 0;
            cdac_sync <= 0;
            old_clock <= 0;
            old_cdac <= 0;
            ticks <= 0;
            clock_edges <= 0;
            cdac_edges <= 0;
            windows <= 0;
            good_aga <= 0;
            good_legacy <= 0;
            ready <= 0;
            aga <= 0;
        end
        else begin
            clock_sync <= { clock_sync [1: 0], divider [2] };
            cdac_sync <= { cdac_sync [1: 0], cdac_in };
            old_clock <= clock_sync [2];
            old_cdac <= cdac_sync [2];
            if (! ready) begin
                if (clock_sync [2] != old_clock) clock_edges <= clock_edges + 1'b1;
                if (cdac_sync [2] != old_cdac) cdac_edges <= cdac_edges + 1'b1;
                if (ticks == WINDOW - 1) begin
                    ticks <= 0;
                    clock_edges <= 0;
                    cdac_edges <= 0;
                    if (windows < SETTLE_WINDOWS) windows <= windows + 1'b1;
                    if (clock_edges >= C280_MIN && clock_edges <= C280_MAX) begin
                        if (good_aga < 8) good_aga <= good_aga + 1'b1;
                    end else good_aga <= 0;
                    if (cdac_edges >= CDAC_MIN && cdac_edges <= CDAC_MAX) begin
                        if (good_legacy < 8) good_legacy <= good_legacy + 1'b1;
                    end else good_legacy <= 0;
                    if (windows >= SETTLE_WINDOWS) begin
                        if (good_aga >= 8 && clock_edges >= C280_MIN && clock_edges <= C280_MAX) begin
                            ready <= 1;
                            aga <= 1;
                        end
                        else if (good_legacy >= 8 && cdac_edges >= CDAC_MIN && cdac_edges <= CDAC_MAX) begin
                            ready <= 1;
                            aga <= 0;
                        end
                    end
                end else ticks <= ticks + 1'b1;
            end
        end
    end
endmodule

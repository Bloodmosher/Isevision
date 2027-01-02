// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// HDMI transmitter setup
//
// Program the external transmitter using the I2C write engine. The setup sequence establishes
// transmitter mode independently of whether the Amiga has produced a valid frame. Completion and
// retry behavior belong to this control path, not the video pixel pipeline.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// RGB888, separate positive syncs, full-range RGB, HDMI video without audio.
// Fixed register values follow the working Terasic/original project setup.
// AVI VIC override uses manual pixel-repeat mode with x1 repetition.

module adv7513_setup # (parameter integer STARTUP_CYCLES = 500000, I2C_HALF = 250, MULTI_OUTPUT = 0) (
    input wire clk, reset_n, enable, pal, custom_timing, interrupt_n, output_720,
    inout wire scl, sda, output reg ready, output reg error
    );
    reg [19: 0] delay_count;
    reg [5: 0] index;
    reg pending, go, configured_pal, configured_custom, configured_720;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] irq_sync;
    wire bus_ready, bus_done, bus_nack;
    reg [15: 0] entry;

    always @ * begin
        case (index)
            0: entry = 16'h9803;
            1: entry = 16'h4110;
            2: entry = 16'h1520;
            3: entry = 16'h1630;
            4: entry = 16'h1846;
            5: entry = 16'h4080;
            6: entry = 16'h49a8;
            7: entry = 16'h5510;
            8: entry = 16'h5628;
            9: entry = 16'h5708;
            10: entry = 16'h3b40;
            11: entry = { 8'h3c, configured_custom ? 8'd0: (configured_720 ? (configured_pal ? 8'd19: 8'd4): (configured_pal ? 8'd31: 8'd16)) };
            12: entry = 16'h4411;
            13: entry = 16'h96f6;
            14: entry = 16'h9902;
            15: entry = 16'h9ae0;
            16: entry = 16'h9c30;
            17: entry = 16'h9d61;
            18: entry = 16'ha2a4;
            19: entry = 16'ha3a4;
            20: entry = 16'ha504;
            21: entry = 16'hab40;
            22: entry = 16'haf16;
            23: entry = 16'hba60;
            24: entry = 16'hd1ff;
            25: entry = 16'hde10;
            26: entry = 16'he460;
            27: entry = 16'hfa7d;
            default: entry = 16'h9803;
        endcase
    end
    i2c_write24 # (.HALF_CYCLES (I2C_HALF)) writer (.clk,.reset_n,.start (go),
    .data ({ 8'h72, entry }),.ready (bus_ready),.done (bus_done),.nack (bus_nack),.scl,.sda);

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            delay_count <= 0;
            index <= 0;
            pending <= 0;
            go <= 0;
            ready <= 0;
            error <= 0;
            configured_pal <= 1;
            configured_custom <= 0;
            configured_720 <= 0;
            irq_sync <= 7;
        end
        else begin
            irq_sync <= { irq_sync [1: 0], interrupt_n };
            go <= 0;
            // Finish an in-flight transaction before restarting the table.
            if (pending) begin
                if (bus_done) begin
                    pending <= 0;
                    if (bus_nack) begin
                        error <= 1;
                        delay_count <= 0;
                    end
                    else if (index == 27) begin
                        ready <= 1;
                        error <= 0;
                    end
                    else index <= index + 1'b1;
                end
            end else if (! enable || (configured_pal != pal || configured_custom != custom_timing || configured_720 != (MULTI_OUTPUT && output_720)) || (ready && ! irq_sync [2])) begin
                ready <= 0;
                index <= 0;
                delay_count <= 0;
                configured_pal <= pal;
                configured_custom <= custom_timing;
                configured_720 <= MULTI_OUTPUT && output_720;
            end else if (delay_count < STARTUP_CYCLES) delay_count <= delay_count + 1'b1;
            else if (! ready && bus_ready && ! go) begin
                go <= 1;
                pending <= 1;
            end
            if (! enable || (configured_pal != pal || configured_custom != custom_timing || configured_720 != (MULTI_OUTPUT && output_720))) ready <= 0;
        end
    end
endmodule

// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// I2C register-write engine
//
// Sequence a device address, register address and data byte with acknowledgement checking.
// Clock/data transitions must obey the bus phase relationship. Busy and done delimit one write
// transaction for the higher-level setup sequencer.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Open-drain three-byte I2C writer, one 50 MHz clock domain.
// Stretching delays the high phase; NACKs are reported after a STOP.

module i2c_write24 # (parameter integer HALF_CYCLES = 250) (
    input wire clk, reset_n, start, input wire [23: 0] data,
    output wire ready, output reg done, nack,
    inout wire scl, sda
    );
    localparam IDLE = 0, START = 1, LOW = 2, HIGH = 3, ACK_LOW = 4, ACK_HIGH = 5,
    STOP_LOW = 6, STOP_HIGH = 7, STOP_RELEASE = 8;
    reg [3: 0] state;
    reg [15: 0] timer;
    reg [23: 0] word;
    reg [4: 0] bit_index;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [1: 0] scl_sync, sda_sync;
    wire scl_low = state == LOW || state == ACK_LOW || state == STOP_LOW;
    wire sda_low = state == START || state == STOP_LOW || state == STOP_HIGH ||
    ((state == LOW || state == HIGH) && ! word [bit_index]);
    assign scl = scl_low ? 1'b0: 1'bz;
    assign sda = sda_low ? 1'b0: 1'bz;
    assign ready = state == IDLE;
    wire high_phase = state == START || state == HIGH || state == ACK_HIGH || state == STOP_HIGH || state == STOP_RELEASE;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            state <= IDLE;
            timer <= 0;
            word <= 0;
            bit_index <= 23;
            done <= 0;
            nack <= 0;
            scl_sync <= 3;
            sda_sync <= 3;
        end
        else begin
            scl_sync <= { scl_sync [0], scl };
            sda_sync <= { sda_sync [0], sda };
            done <= 0;
            if (state == IDLE) begin
                timer <= 0;
                if (start) begin
                    word <= data;
                    bit_index <= 23;
                    nack <= 0;
                    state <= START;
                end
            end else if (high_phase && ! scl_sync [1]) timer <= 0;
            else if (timer == HALF_CYCLES - 1) begin
                timer <= 0;
                case (state)
                    START: state <= LOW;
                    LOW: state <= HIGH;
                    HIGH: if (bit_index [2: 0] == 0) state <= ACK_LOW;
                    else begin
                        bit_index <= bit_index - 1'b1;
                        state <= LOW;
                    end
                    ACK_LOW: state <= ACK_HIGH;
                    ACK_HIGH: begin
                        if (sda_sync [1]) nack <= 1;
                        if (bit_index == 0 || sda_sync [1]) state <= STOP_LOW;
                        else begin
                            bit_index <= bit_index - 1'b1;
                            state <= LOW;
                        end
                    end
                    STOP_LOW: state <= STOP_HIGH;
                    STOP_HIGH: state <= STOP_RELEASE;
                    STOP_RELEASE: begin
                        done <= 1;
                        state <= IDLE;
                    end
                    default: state <= IDLE;
                endcase
            end else timer <= timer + 1'b1;
        end
    end
endmodule

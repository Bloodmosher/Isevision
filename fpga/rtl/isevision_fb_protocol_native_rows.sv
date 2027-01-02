// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Native address interpretation
//
// Map protocol row addresses into the persistent framebuffer layout while preserving the
// existing address width and component/bank organization. This is address interpretation, not
// scaling; HDMI scaling occurs later in the pixel domain.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Retained native upload state. Geometry is supplied by a qualified timing service.
// Unknown startup state suppresses addresses until an actual reload instruction.
// Registers survive frame/control events; only complete packets replace them.

module isevision_fb_protocol_native_rows (
    input wire timing_verified, input wire [15: 0] copro_first_row,
    input wire [8: 0] payload_byte_origin,
    input wire clk, reset_n, hs, vs, control_valid, input wire [19: 0] control_word,
    input wire packet_start, input wire [2: 0] packet_kind, input wire [19: 0] packet_command,
    input wire packet_byte_valid, input wire [7: 0] packet_data, input wire packet_finish, packet_good,
    output wire [16: 0] row_base, output wire row_valid, output wire fault,
    output reg register_commit, output reg [31: 0] register_blocks
    );
    (* ramstyle = "M10K" *) reg [7: 0] copro_memory [0: 1023];
    reg active_bank, write_bank, register_valid, collecting, tap_fault, collect_upload;
    reg [9: 0] count;
    reg [16: 0] address_work, address_load;
    reg old_hs, old_vs, qualified, upload_field;
    reg [15: 0] relative_row;
    reg [1: 0] launch;
    reg timing_ok;
    reg [15: 0] first_row;
    reg [8: 0] byte_origin;
    wire hfall = old_hs && ! hs, vfall = old_vs && ! vs;
    wire in_copro = relative_row >= first_row && relative_row < first_row + 290;
    wire next_copro = relative_row + 16'd1 >= first_row && relative_row + 16'd1 < first_row + 290;
    wire [15: 0] FIRST_ROW = first_row;
    wire [15: 0] copro_offset = relative_row - FIRST_ROW;
    wire [8: 0] copro_index = in_copro ? copro_offset [8: 0]: 9'd0;
    reg [7: 0] copro;
    reg copro_valid;
    reg [16: 0] aligned_address;

    always @ (posedge clk) begin
        copro <= copro_memory [{ active_bank, copro_index }];
        copro_valid <= register_valid && in_copro;
        aligned_address <= address_load;
        if (collecting && packet_byte_valid && count < 290 && ! tap_fault)
        copro_memory [{ write_bank, count [8: 0] }] <= packet_data;
    end
    reg [16: 0] current_base, next_base;
    reg known, in_line;
    assign row_base = current_base + { 8'd0, byte_origin };
    assign fault = tap_fault;
    assign row_valid = timing_ok && qualified && upload_field && in_line && known && ! fault;

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            current_base <= 0;
            next_base <= 0;
            known <= 0;
            in_line <= 0;
        end
        else if (vfall || control_valid) begin
            current_base <= 0;
            next_base <= 0;
            known <= 0;
            in_line <= 0;
        end
        else begin
            if (hfall && qualified && upload_field && in_copro) begin
                in_line <= 0;
                if (in_line && known) next_base <= current_base + 17'd371;
            end
            if (launch [1]) begin
                in_line <= 1;
                if (! copro_valid) known <= 0;
                else if (! copro [7]) begin
                    current_base <= aligned_address;
                    known <= 1;
                end
                else if (known) current_base <= next_base;
            end
        end
    end

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            timing_ok <= 0;
            first_row <= 0;
            byte_origin <= 0;
            active_bank <= 0;
            write_bank <= 1;
            register_valid <= 0;
            collecting <= 0;
            tap_fault <= 0;
            count <= 0;
            address_work <= 0;
            address_load <= 0;
            collect_upload <= 0;
            register_commit <= 0;
            register_blocks <= 0;
            old_hs <= 1;
            old_vs <= 1;
            qualified <= 0;
            upload_field <= 0;
            relative_row <= 0;
            launch <= 0;
        end else begin
            old_hs <= hs;
            old_vs <= vs;
            register_commit <= 0;
            launch <= { launch [0], hfall && qualified && upload_field && next_copro };
            if (hfall && qualified && relative_row != 65535) relative_row <= relative_row + 1'b1;
            if (control_valid) begin
                timing_ok <= timing_verified && copro_first_row >= 4 && copro_first_row < 1024;
                first_row <= copro_first_row;
                byte_origin <= payload_byte_origin;
                qualified <= 1;
                upload_field <= | control_word [17: 12];
                relative_row <= 0;
                launch <= 0;
            end
            if (vfall) begin
                qualified <= 0;
                upload_field <= 0;
                relative_row <= 0;
                launch <= 0;
            end
            if (! tap_fault) begin
                if (packet_start) begin
                    if (collecting || packet_byte_valid || packet_finish) tap_fault <= 1;
                    else if (packet_kind == 1 && packet_command [5]) begin
                        collecting <= 1;
                        collect_upload <= | packet_command [17: 12];
                        write_bank <= ! active_bank;
                        count <= 0;
                        address_work <= 0;
                    end
                end
                if (collecting && packet_byte_valid) begin
                    if (count >= 294) tap_fault <= 1;
                    else begin
                        count <= count + 1'b1;
                        if (count >= 291) address_work <= { address_work [8: 0], packet_data };
                    end
                end
                if (collecting && packet_finish) begin
                    collecting <= 0;
                    if (packet_byte_valid || packet_start || (packet_good && count != 294) || (! packet_good && collect_upload)) tap_fault <= 1;
                    // Bad live packets touched only the inactive bank. Retain the last
                    // complete CoPro/address and allow the next valid packet to replace it.
                    else if (packet_good) begin
                        active_bank <= write_bank;
                        address_load <= address_work;
                        register_valid <= 1;
                        register_commit <= 1;
                        register_blocks <= register_blocks + 1'b1;
                    end
                end
            end
        end
    end
endmodule

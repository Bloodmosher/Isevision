// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Indexed logo ROM
//
// Read a palette index from the logo bitmap and expand it to RGB. The bitmap and palette files
// are kept byte-identical to the approved logo. Registered stages align the logo mask with its
// color output.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// 512x64 menu logo at (32,32), with an 8px black margin on every side.
// The 528x80 panel fits both 1080p and 720p.
// Four raster-clock stages, matching the menu/video stage before HDMI output.

module video_menu_logo (input wire clk, reset_n, frame_start, opened, raw_de,
    input wire [11: 0] x, y, output wire [23: 0] rgb, output wire mask);
    reg show;

    always @ (posedge clk or negedge reset_n)
    if (! reset_n) show <= 0;
    else if (frame_start) show <= opened;
    (* ramstyle = "M10K" *) reg [7: 0] pixels [0: 32767];
    reg [23: 0] palette [0: 255];
    initial begin
        $readmemh ("rtl/menu_logo_pixels.hex", pixels);
        $readmemh ("rtl/menu_logo_palette.hex", palette);
    end
    wire [11: 0] sx = x - 12'd32, sy = y - 12'd32;
    wire inside_image = x >= 32 && x < 544 && y >= 32 && y < 96;
    wire inside_panel = x >= 24 && x < 552 && y >= 24 && y < 104;
    reg [2: 0] image_valid;
    reg [14: 0] address;
    reg [7: 0] index1;
    (* preserve *) reg [7: 0] index2;
    reg [23: 0] color3;
    assign rgb = color3;
    assign mask = valid [3];
    (* altera_attribute = "-name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [3: 0] valid;

    always @ (posedge clk) begin
        address <= { sy [5: 0], sx [8: 0] };
        index1 <= pixels [address];
        index2 <= index1;
        image_valid <= { image_valid [1: 0], inside_image };
        color3 <= image_valid [2] ? palette [index2]: 24'h000000;
    end

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            valid <= 0;
        end
        else begin
            valid <= { valid [2: 0], show && raw_de && inside_panel };
        end
    end
endmodule

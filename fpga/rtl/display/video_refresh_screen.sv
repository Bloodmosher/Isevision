// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// Refresh-counter overlay
//
// Convert measured refresh information into glyph pixels at the selected corner. The overlay
// mask and RGB are registered together so enabling the counter cannot shift the underlying
// video.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

// Four-stage overlay, same diagnostic glyphs at 2x size. Corner changes at frame start.

module video_refresh_screen # (parameter MULTI_OUTPUT = 0) (input wire output_720, input wire clk,
    reset_n, frame_start, enabled,
    input wire [1: 0] corner, input wire [19: 0] input_bcd, output_bcd,
    input wire input_valid, output_valid, interlaced, input wire [11: 0] x, y, input wire raw_de,
    output reg [23: 0] rgb, output reg mask);
    (* ramstyle = "M10K" *) reg [7: 0] glyphs [0: 1023];
    (* ramstyle = "M10K" *) reg [7: 0] labels [0: 63];
    (* ramstyle = "M10K" *) reg [7: 0] native_labels [0: 511];
    integer i, m, c, t;
    initial begin
        for (i = 0; i < 1024; i = i + 1) glyphs [i] = 0;
        for (i = 0; i < 64; i = i + 1) labels [i] = 32;
        glyphs [363] = 8'hf8;
        glyphs [384] = 8'h70;
        glyphs [385] = 8'h88;
        glyphs [386] = 8'h98;
        glyphs [387] = 8'ha8;
        glyphs [388] = 8'hc8;
        glyphs [389] = 8'h88;
        glyphs [390] = 8'h70;
        glyphs [392] = 8'h20;
        glyphs [393] = 8'h60;
        glyphs [394] = 8'h20;
        glyphs [395] = 8'h20;
        glyphs [396] = 8'h20;
        glyphs [397] = 8'h20;
        glyphs [398] = 8'h70;
        glyphs [400] = 8'h70;
        glyphs [401] = 8'h88;
        glyphs [402] = 8'h08;
        glyphs [403] = 8'h10;
        glyphs [404] = 8'h20;
        glyphs [405] = 8'h40;
        glyphs [406] = 8'hf8;
        glyphs [408] = 8'hf0;
        glyphs [409] = 8'h08;
        glyphs [410] = 8'h08;
        glyphs [411] = 8'h70;
        glyphs [412] = 8'h08;
        glyphs [413] = 8'h08;
        glyphs [414] = 8'hf0;
        glyphs [416] = 8'h10;
        glyphs [417] = 8'h30;
        glyphs [418] = 8'h50;
        glyphs [419] = 8'h90;
        glyphs [420] = 8'hf8;
        glyphs [421] = 8'h10;
        glyphs [422] = 8'h10;
        glyphs [424] = 8'hf8;
        glyphs [425] = 8'h80;
        glyphs [426] = 8'h80;
        glyphs [427] = 8'hf0;
        glyphs [428] = 8'h08;
        glyphs [429] = 8'h08;
        glyphs [430] = 8'hf0;
        glyphs [432] = 8'h70;
        glyphs [433] = 8'h80;
        glyphs [434] = 8'h80;
        glyphs [435] = 8'hf0;
        glyphs [436] = 8'h88;
        glyphs [437] = 8'h88;
        glyphs [438] = 8'h70;
        glyphs [440] = 8'hf8;
        glyphs [441] = 8'h08;
        glyphs [442] = 8'h10;
        glyphs [443] = 8'h20;
        glyphs [444] = 8'h40;
        glyphs [445] = 8'h40;
        glyphs [446] = 8'h40;
        glyphs [448] = 8'h70;
        glyphs [449] = 8'h88;
        glyphs [450] = 8'h88;
        glyphs [451] = 8'h70;
        glyphs [452] = 8'h88;
        glyphs [453] = 8'h88;
        glyphs [454] = 8'h70;
        glyphs [456] = 8'h70;
        glyphs [457] = 8'h88;
        glyphs [458] = 8'h88;
        glyphs [459] = 8'h78;
        glyphs [460] = 8'h08;
        glyphs [461] = 8'h08;
        glyphs [462] = 8'h70;
        glyphs [520] = 8'h70;
        glyphs [521] = 8'h88;
        glyphs [522] = 8'h88;
        glyphs [523] = 8'hf8;
        glyphs [524] = 8'h88;
        glyphs [525] = 8'h88;
        glyphs [526] = 8'h88;
        glyphs [528] = 8'hf0;
        glyphs [529] = 8'h88;
        glyphs [530] = 8'h88;
        glyphs [531] = 8'hf0;
        glyphs [532] = 8'h88;
        glyphs [533] = 8'h88;
        glyphs [534] = 8'hf0;
        glyphs [536] = 8'h78;
        glyphs [537] = 8'h80;
        glyphs [538] = 8'h80;
        glyphs [539] = 8'h80;
        glyphs [540] = 8'h80;
        glyphs [541] = 8'h80;
        glyphs [542] = 8'h78;
        glyphs [544] = 8'hf0;
        glyphs [545] = 8'h88;
        glyphs [546] = 8'h88;
        glyphs [547] = 8'h88;
        glyphs [548] = 8'h88;
        glyphs [549] = 8'h88;
        glyphs [550] = 8'hf0;
        glyphs [552] = 8'hf8;
        glyphs [553] = 8'h80;
        glyphs [554] = 8'h80;
        glyphs [555] = 8'hf0;
        glyphs [556] = 8'h80;
        glyphs [557] = 8'h80;
        glyphs [558] = 8'hf8;
        glyphs [560] = 8'hf8;
        glyphs [561] = 8'h80;
        glyphs [562] = 8'h80;
        glyphs [563] = 8'hf0;
        glyphs [564] = 8'h80;
        glyphs [565] = 8'h80;
        glyphs [566] = 8'h80;
        glyphs [568] = 8'h78;
        glyphs [569] = 8'h80;
        glyphs [570] = 8'h80;
        glyphs [571] = 8'hb8;
        glyphs [572] = 8'h88;
        glyphs [573] = 8'h88;
        glyphs [574] = 8'h78;
        glyphs [576] = 8'h88;
        glyphs [577] = 8'h88;
        glyphs [578] = 8'h88;
        glyphs [579] = 8'hf8;
        glyphs [580] = 8'h88;
        glyphs [581] = 8'h88;
        glyphs [582] = 8'h88;
        glyphs [584] = 8'h70;
        glyphs [585] = 8'h20;
        glyphs [586] = 8'h20;
        glyphs [587] = 8'h20;
        glyphs [588] = 8'h20;
        glyphs [589] = 8'h20;
        glyphs [590] = 8'h70;
        glyphs [592] = 8'h38;
        glyphs [593] = 8'h10;
        glyphs [594] = 8'h10;
        glyphs [595] = 8'h10;
        glyphs [596] = 8'h10;
        glyphs [597] = 8'h90;
        glyphs [598] = 8'h60;
        glyphs [600] = 8'h88;
        glyphs [601] = 8'h90;
        glyphs [602] = 8'ha0;
        glyphs [603] = 8'hc0;
        glyphs [604] = 8'ha0;
        glyphs [605] = 8'h90;
        glyphs [606] = 8'h88;
        glyphs [608] = 8'h80;
        glyphs [609] = 8'h80;
        glyphs [610] = 8'h80;
        glyphs [611] = 8'h80;
        glyphs [612] = 8'h80;
        glyphs [613] = 8'h80;
        glyphs [614] = 8'hf8;
        glyphs [616] = 8'h88;
        glyphs [617] = 8'hd8;
        glyphs [618] = 8'ha8;
        glyphs [619] = 8'ha8;
        glyphs [620] = 8'h88;
        glyphs [621] = 8'h88;
        glyphs [622] = 8'h88;
        glyphs [624] = 8'h88;
        glyphs [625] = 8'hc8;
        glyphs [626] = 8'ha8;
        glyphs [627] = 8'h98;
        glyphs [628] = 8'h88;
        glyphs [629] = 8'h88;
        glyphs [630] = 8'h88;
        glyphs [632] = 8'h70;
        glyphs [633] = 8'h88;
        glyphs [634] = 8'h88;
        glyphs [635] = 8'h88;
        glyphs [636] = 8'h88;
        glyphs [637] = 8'h88;
        glyphs [638] = 8'h70;
        glyphs [640] = 8'hf0;
        glyphs [641] = 8'h88;
        glyphs [642] = 8'h88;
        glyphs [643] = 8'hf0;
        glyphs [644] = 8'h80;
        glyphs [645] = 8'h80;
        glyphs [646] = 8'h80;
        glyphs [648] = 8'h70;
        glyphs [649] = 8'h88;
        glyphs [650] = 8'h88;
        glyphs [651] = 8'h88;
        glyphs [652] = 8'ha8;
        glyphs [653] = 8'h90;
        glyphs [654] = 8'h68;
        glyphs [656] = 8'hf0;
        glyphs [657] = 8'h88;
        glyphs [658] = 8'h88;
        glyphs [659] = 8'hf0;
        glyphs [660] = 8'ha0;
        glyphs [661] = 8'h90;
        glyphs [662] = 8'h88;
        glyphs [664] = 8'h78;
        glyphs [665] = 8'h80;
        glyphs [666] = 8'h80;
        glyphs [667] = 8'h70;
        glyphs [668] = 8'h08;
        glyphs [669] = 8'h08;
        glyphs [670] = 8'hf0;
        glyphs [672] = 8'hf8;
        glyphs [673] = 8'h20;
        glyphs [674] = 8'h20;
        glyphs [675] = 8'h20;
        glyphs [676] = 8'h20;
        glyphs [677] = 8'h20;
        glyphs [678] = 8'h20;
        glyphs [680] = 8'h88;
        glyphs [681] = 8'h88;
        glyphs [682] = 8'h88;
        glyphs [683] = 8'h88;
        glyphs [684] = 8'h88;
        glyphs [685] = 8'h88;
        glyphs [686] = 8'h70;
        glyphs [688] = 8'h88;
        glyphs [689] = 8'h88;
        glyphs [690] = 8'h88;
        glyphs [691] = 8'h88;
        glyphs [692] = 8'h88;
        glyphs [693] = 8'h50;
        glyphs [694] = 8'h20;
        glyphs [696] = 8'h88;
        glyphs [697] = 8'h88;
        glyphs [698] = 8'h88;
        glyphs [699] = 8'ha8;
        glyphs [700] = 8'ha8;
        glyphs [701] = 8'ha8;
        glyphs [702] = 8'h50;
        glyphs [704] = 8'h88;
        glyphs [705] = 8'h88;
        glyphs [706] = 8'h50;
        glyphs [707] = 8'h20;
        glyphs [708] = 8'h50;
        glyphs [709] = 8'h88;
        glyphs [710] = 8'h88;
        glyphs [712] = 8'h88;
        glyphs [713] = 8'h88;
        glyphs [714] = 8'h50;
        glyphs [715] = 8'h20;
        glyphs [716] = 8'h20;
        glyphs [717] = 8'h20;
        glyphs [718] = 8'h20;
        glyphs [720] = 8'hf8;
        glyphs [721] = 8'h08;
        glyphs [722] = 8'h10;
        glyphs [723] = 8'h20;
        glyphs [724] = 8'h40;
        glyphs [725] = 8'h80;
        glyphs [726] = 8'hf8;
        glyphs [337] = 8'h48;
        glyphs [373] = 8'h30;
        glyphs [374] = 8'h30;
        glyphs [363] = 8'hf8;
        labels [0] = 8'd73;
        labels [1] = 8'd78;
        labels [2] = 8'd32;
        labels [3] = 8'd32;
        labels [4] = 8'd48;
        labels [5] = 8'd48;
        labels [6] = 8'd48;
        labels [7] = 8'd46;
        labels [8] = 8'd48;
        labels [9] = 8'd48;
        labels [10] = 8'd32;
        labels [11] = 8'd72;
        labels [12] = 8'd90;
        labels [13] = 8'd32;
        labels [14] = 8'd70;
        labels [15] = 8'd82;
        labels [16] = 8'd65;
        labels [17] = 8'd77;
        labels [18] = 8'd69;
        labels [32] = 8'd79;
        labels [33] = 8'd85;
        labels [34] = 8'd84;
        labels [35] = 8'd32;
        labels [36] = 8'd48;
        labels [37] = 8'd48;
        labels [38] = 8'd48;
        labels [39] = 8'd46;
        labels [40] = 8'd48;
        labels [41] = 8'd48;
        labels [42] = 8'd32;
        labels [43] = 8'd72;
        labels [44] = 8'd90;
        for (m = 0; m < 2; m = m + 1) for (c = 0; c < 4; c = c + 1) for (t = 0; t < 64; t = t + 1)
        native_labels [(m * 4 + c) * 64 + (((t / 32) + ((m == 1 && c >= 2) ? 1: 0)) % 2) * 32 + ((t % 32 + ((m == 1 && c % 2 == 1) ? 26: 2)) % 32)] = labels [t];

    end
    reg show, iv, ov, laced;
    reg [1: 0] position;
    reg [19: 0] ib, ob;
    wire [11: 0] mx = x + ((MULTI_OUTPUT && output_720 && position [0]) ? 12'd640: 12'd0);
    wire [11: 0] my = y + ((MULTI_OUTPUT && output_720 && position [1]) ? 12'd368: 12'd0);
    // 320x32 panel, 32px horizontal margin, top 32 or bottom 1024.
    // Origins are multiples of 16 so glyph subcoordinates come directly from raster bits.
    wire [4: 0] col = mx [8: 4] - 5'd2;
    // Right origin=1568, whose low five cell bits also equal 2.
    // Decode both mode windows in parallel so the high-fanout output-mode
    // select enters only the final mux, not two dependent window muxes.
    wire left_area = x >= 32 && x < 352;
    wire top_area = y >= 32 && y < 64;
    (* keep *) wire full_area = (position [0] ? (x >= 1568 && x < 1888): left_area) &&
    (position [1] ? (y >= 1024 && y < 1056): top_area);
    (* keep *) wire small_area = (position [0] ? (x >= 928 && x < 1248): left_area) &&
    (position [1] ? (y >= 656 && y < 688): top_area);
    wire inside_area = (MULTI_OUTPUT && output_720) ? small_area: full_area;
    wire row = my [4];
    reg [7: 0] label_banks [0: 7];
    reg [2: 0] label_select;
    wire [7: 0] label1 = label_banks [label_select];
    reg [7: 0] char2, bits3;
    reg [4: 0] col1;
    reg row1;
    reg [19: 0] digits1;
    reg good1, laced1;
    reg [2: 0] gx1, gx2, gx3, gy1, gy2;
    reg v1, v2, v3;
    reg [3: 0] digit;

    always @ * case (col1)
        4: digit = digits1 [19: 16];
        5: digit = digits1 [15: 12];
        6: digit = digits1 [11: 8];
        8: digit = digits1 [7: 4];
        9: digit = digits1 [3: 0];
        default: digit = 0;
    endcase

    always @ (posedge clk or negedge reset_n) begin
        if (! reset_n) begin
            show <= 0;
            position <= 0;
            ib <= 0;
            ob <= 0;
            iv <= 0;
            ov <= 0;
            laced <= 0;
            label_select <= 0;
            for (integer b = 0; b < 8; b = b + 1) label_banks [b] <= 32;
            char2 <= 32;
            bits3 <= 0;
            col1 <= 0;
            row1 <= 0;
            digits1 <= 0;
            good1 <= 0;
            laced1 <= 0;
            gx1 <= 0;
            gx2 <= 0;
            gx3 <= 0;
            gy1 <= 0;
            gy2 <= 0;
            v1 <= 0;
            v2 <= 0;
            v3 <= 0;
            rgb <= 0;
            mask <= 0;
        end else begin
            if (frame_start) begin
                show <= enabled;
                position <= corner;
                ib <= input_bcd;
                ob <= output_bcd;
                iv <= input_valid;
                ov <= output_valid;
                laced <= interlaced;
            end
            label_select <= { (MULTI_OUTPUT && output_720), position };
            for (integer b = 0; b < 8; b = b + 1) label_banks [b] <= native_labels [b * 64 + { y [4], x [8: 4] }];
            col1 <= col;
            row1 <= row;
            digits1 <= row ? ob: ib;
            good1 <= row ? ov: iv;
            laced1 <= laced;
            gx1 <= mx [3: 1];
            gy1 <= my [3: 1];
            v1 <= show && inside_area && raw_de;
            char2 <= label1;
            if (col1 >= 4 && col1 <= 9 && col1 != 7) char2 <= good1 ? (8'd48 + { 4'd0, digit }): 8'd45;
            if (! row1 && laced1) case (col1)
                14: char2 <= 70;
                15: char2 <= 73;
                16: char2 <= 69;
                17: char2 <= 76;
                18: char2 <= 68;
                default:;
            endcase
            gx2 <= gx1;
            gy2 <= gy1;
            v2 <= v1;
            bits3 <= glyphs [{ char2 [6: 0], gy2 }];
            gx3 <= gx2;
            v3 <= v2;
            mask <= v3;
            rgb <= bits3 [7 - gx3] ? 24'hd0ffe0: 24'h101820;
        end
    end
endmodule

// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
// See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

// System integration and clock-domain boundaries
//
// The top connects automatic interface detection, native AGA capture, CDAC-based ECS capture,
// DDR storage and HDMI composition. Machine selection is latched for the reset lifetime; it does
// not multiplex live clock nets. Signals ending in _cap, _mem and _pix belong to different clock
// domains. Multi-bit transactions cross through mailboxes or FIFOs; a bank of independently
// synchronized bits would not preserve a coherent packet. Empty constant branches retain the
// established hierarchy names used by timing constraints, while the old experimental
// implementations are omitted from this release.
// See docs/ARCHITECTURE.md for clock domains and end-to-end data flow.

`default_nettype none
// Automatic Amiga-to-HDMI: SD firmware enables DDR through FPGA Manager GPO.

module a4k_video_top # (parameter POST_COMPOSE_BLOOM = 0, ISEVISION_FB_SDK_ROWS = 0, ISEVISION_FB_SDK_IMAGE_X = 409,
    ISEVISION_FB_SDK_REGISTER_X = 337, ISEVISION_FB_SDK_FIRST_ROW = 18, BLOOM_ADJUST = 0, BLOOM_DIAGNOSTIC = 0,
    BLOOM_BUILD = 0, STARTUP_SPLASH_ENABLE = 1, ISEVISION_FB_MENU_FLOW = 0, ISEVISION_FB_ALTERNATE_ARENA = 0,
    ISEVISION_FB_SCENE_RELOAD = 0, ISEVISION_FB_LIVE_PRESENTATION = 0, ISEVISION_FB_LIVE_DISPLAY = 0,
    ISEVISION_FB_ARENA_PANORAMA = 0, ISEVISION_FB_DEBUG_RGB_KEY = 0, ISEVISION_FB_DEFER_AMIGA_SELECTION = 0,
    ISEVISION_FB_ARENA_CHECK = 0, ISEVISION_FB_VIEWPORT_ALIGN = 0, ISEVISION_FB_NATIVE_ALIGNMENT = 0,
    ISEVISION_FB_GAME_CHECK = 0, ISEVISION_FB_RANGE_FIRST_ROW = 16, ISEVISION_FB_RANGE_LAST_ROW = 23,
    ISEVISION_FB_RANGE_GAME_TRIGGER = 0, ISEVISION_FB_RAW_ROW = 24, ISEVISION_FB_RAW_TRACE = 0, ISEVISION_FB_GAME_STREAM_TEST = 0,
    ISEVISION_FB_DISPLAY_TEST = 0, ISEVISION_FB_DDR_TEST = 0, ISEVISION_FB_FREE_IMAGE = 0, ISEVISION_FB_FRAMEBUFFER = 0,
    ISEVISION_FB_EVENT_TRACE = 0, ISEVISION_FB_UPLOAD_CHECK = 0, ISEVISION_FB_OBSERVER = 0, ISEVISION_FB_IMAGE_TRACE = 0,
    ISEVISION_FB_IMAGE_TRACE_ROW = 0, ISEVISION_FB_IMAGE_TRACE_SINGLE = 0, ISEVISION_FB_IMAGE_TRACE_UPLOAD = 0,
    ISEVISION_FB_IMAGE_TRACE_START_X = 0, ISEVISION_FB_IMAGE_TRACE_BYTES = 0, DIAGNOSTIC = 0, WEAVE_ENABLE = 0,
    WEAVE_SWAP_FIELDS = 0, WEAVE_PAL_SWAP_FIELDS = 0, INTEGER_SCALE_TEST = 0, HORIZONTAL_FILTER = 0) (
    input FPGA_CLK1_50,
    output [14: 0] HPS_DDR3_ADDR,
    output [2: 0] HPS_DDR3_BA,
    output HPS_DDR3_CAS_N,
    output HPS_DDR3_CKE,
    output HPS_DDR3_CK_N,
    output HPS_DDR3_CK_P,
    output HPS_DDR3_CS_N,
    output [3: 0] HPS_DDR3_DM,
    inout [31: 0] HPS_DDR3_DQ,
    inout [3: 0] HPS_DDR3_DQS_N,
    inout [3: 0] HPS_DDR3_DQS_P,
    output HPS_DDR3_ODT,
    output HPS_DDR3_RAS_N,
    output HPS_DDR3_RESET_N,
    input HPS_DDR3_RZQ,
    output HPS_DDR3_WE_N,
    input [1: 0] KEY,
    output [7: 0] LED,
    input [3: 0] SW,
    input [35: 0] GPIO_1,
    input MENU_BUTTON_N,
    inout HDMI_I2C_SCL, HDMI_I2C_SDA,
    input HDMI_TX_INT,
    output HDMI_TX_CLK,
    output reg HDMI_TX_DE, HDMI_TX_HS, HDMI_TX_VS,
    output reg [23: 0] HDMI_TX_D,
    output HDMI_I2S, HDMI_LRCLK, HDMI_MCLK, HDMI_SCLK
    );

    wire [31: 0] boot_gpo, settings_gpi, normal_settings_gpi, trace_gpi;
    wire trace_busy, trace_request;
    wire [3: 0] trace_status;
    wire carrier_log_active = 0;
    wire [31: 0] carrier_log_gpi = 0;
    wire sample_active = 0;
    wire [31: 0] sample_gpi = 0;
    assign settings_gpi = sample_active ? sample_gpi: carrier_log_active ? carrier_log_gpi: (trace_busy ? trace_gpi: normal_settings_gpi);
    // FPGA Manager GPO: bit 0 = DDR ready, bit 1 = diagnostic bars.
    // GPI signature lets the boot script reject an incompatible FPGA image.
    cyclonev_hps_interface_mpu_general_purpose boot_io (
    .gp_in (settings_gpi),.gp_out (boot_gpo));
    wire boot_memory_ready, boot_test_bars;
    video_boot_control boot_control (.clk (FPGA_CLK1_50),.reset_n (ref_reset_n),
    .ready_async (boot_gpo [0]),.bars_async (boot_gpo [1]),
    .memory_ready (boot_memory_ready),.test_bars (boot_test_bars));
    wire DDR3_CLK, hps_reset_n, pll_locked, reset_n;
    wire global_reset_n = hps_reset_n && pll_locked;
    reset_release mem_reset (.clk (DDR3_CLK),.async_reset_n (global_reset_n),.reset_n);
    wire ref_reset_n, cap_reset_n, pixel_reset_n;
    wire field_hs;
    wire machine_ready, aga_ref;
    // Interface detection uses the stable reference clock before either capture
    // path is enabled. The result is synchronized into each consuming domain.
    universal_detect machine_detector (.clk (FPGA_CLK1_50),.reset_n (ref_reset_n),
    .c280_in (GPIO_1 [32]),.cdac_in (GPIO_1 [18]),.ready (machine_ready),.aga (aga_ref));
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] aga_mem;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [3: 0] detected_mem;

    always @ (posedge DDR3_CLK or negedge reset_n)
    if (! reset_n) begin
        aga_mem <= 0;
        detected_mem <= 0;
    end
    else begin
        aga_mem <= { aga_mem [1: 0], aga_ref };
        detected_mem <= { detected_mem [2: 0], machine_ready };
    end

    wire [23: 0] amiga_rgb;
    wire c280, amiga_hs, amiga_vs, amiga_vs_raw, amiga_blank;
    amiga_rgb_map pins (.gpio (GPIO_1),.rgb (amiga_rgb),.c280,
    .hsync_n (amiga_hs),.vsync_n (amiga_vs_raw),.blank (amiga_blank));
    // Explicit delay cells repair the measured external VS hold path in weave builds.
    // Logical value and capture edge are unchanged; the original bob path bypasses them.
    generate if (WEAVE_ENABLE) begin: weave_vs_hold
            (* keep *) wire [2: 0] delayed_vs;
            lcell delay0 (.in (amiga_vs_raw),.out (delayed_vs [0]));
            lcell delay1 (.in (delayed_vs [0]),.out (delayed_vs [1]));
            lcell delay2 (.in (delayed_vs [1]),.out (delayed_vs [2]));
            assign amiga_vs = delayed_vs [2];
            (* keep *) wire [2: 0] delayed_hs;
            lcell hs_delay0 (.in (amiga_hs),.out (delayed_hs [0]));
            lcell hs_delay1 (.in (delayed_hs [0]),.out (delayed_hs [1]));
            lcell hs_delay2 (.in (delayed_hs [1]),.out (delayed_hs [2]));
            assign field_hs = delayed_hs [2];
        end else begin
// Unreachable alternative removed from the fixed release configuration.
end
    endgenerate
    reset_release ref_reset (.clk (FPGA_CLK1_50),.async_reset_n (global_reset_n),.reset_n (ref_reset_n));
    reset_release cap_reset (.clk (c280),.async_reset_n (global_reset_n && machine_ready && aga_ref),
    .reset_n (cap_reset_n));
    wire observation_valid, signal_lost, mode_locked, pal, high_scan, interlaced, highgfx, mode_changed;
    wire [31: 0] line_ticks, field_ticks, vs_phase_ticks, measured_field_ticks;
    video_sync_meter meter (.clk (FPGA_CLK1_50),.reset_n (ref_reset_n),
    .hsync_n_async (amiga_hs),.vsync_n_async (amiga_vs),.observation_valid,
    .signal_lost,.line_ticks,.field_ticks,.vs_phase_ticks);
    video_mode_classifier classifier (.clk (FPGA_CLK1_50),.reset_n (ref_reset_n),
    .observation_valid,.line_ticks,.field_ticks,.vs_phase_ticks,.signal_lost,
    .locked (mode_locked),.pal,.high_scan,.interlaced,.highgfx,.mode_changed,.measured_field_ticks);
    // Bit 3 selects custom monitor timings; bits 2:1 identify the timing profile.
    // video_capture_profile maps control flags to parity-safe packet/DDR metadata.
    wire [3: 0] mode_flags = { highgfx, pal, high_scan, interlaced };
    wire published_mem, selected_mem;
    reg published_toggle, selected_toggle;

    always @ (posedge DDR3_CLK or negedge reset_n)
    if (! reset_n) begin
        published_toggle <= 0;
        selected_toggle <= 0;
    end
    else begin
        if (published_mem) published_toggle <= ~ published_toggle;
        if (selected_mem) selected_toggle <= ~ selected_toggle;
    end
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] published_ref, selected_ref;
    reg published_last, selected_last;

    always @ (posedge FPGA_CLK1_50 or negedge ref_reset_n)
    if (! ref_reset_n) begin
        published_ref <= 0;
        selected_ref <= 0;
        published_last <= 0;
        selected_last <= 0;
    end
    else begin
        published_ref <= { published_ref [1: 0], published_toggle };
        selected_ref <= { selected_ref [1: 0], selected_toggle };
        published_last <= published_ref [2];
        selected_last <= selected_ref [2];
    end
    wire [31: 0] late_starts;
    wire rate_run, rate_fault, program_fault, program_busy, program_done, program_start;
    wire [39: 0] rate_multiplier;
    wire [31: 0] average_ticks, selection_age;
    wire mgmt_read, mgmt_write, mgmt_waitrequest;
    wire [5: 0] mgmt_address;
    wire [31: 0] mgmt_writedata, mgmt_readdata;
    generate if (DIAGNOSTIC) begin: diagnostic_rate
            // Inactive historical configuration removed; release scope retained.
        end else begin: normal_rate
            video_rate_match rate_match (.diag_clear (diag_clear_ref),.late_starts (late_starts),.clk (FPGA_CLK1_50),
            .reset_n (ref_reset_n),
            .mode_locked,.mode_flags,.observation_valid,.field_ticks,
            .published (published_ref [2] ^ published_last),.selected (selected_ref [2] ^ selected_last),
            .output_available (clock_ready && hdmi_ready),.program_busy,.program_done,.program_fault,
            .program_start,.multiplier (rate_multiplier),.run (rate_run),.range_fault (rate_fault),
            .average_ticks,.selection_age);
        end
    endgenerate
    video_pll_programmer pll_programmer (.clk (FPGA_CLK1_50),.reset_n (hps_reset_n),
    .start (program_start),.multiplier (rate_multiplier),.busy (program_busy),.done (program_done),.fault (program_fault),
    .mgmt_read,.mgmt_write,.mgmt_address,.mgmt_writedata,.mgmt_readdata,.mgmt_waitrequest);
    wire pixel_clk, video_plls_locked, clock_enable, select_ntsc, clock_ready;
    localparam MULTI_OUTPUT = WEAVE_ENABLE && HORIZONTAL_FILTER && ! INTEGER_SCALE_TEST && ! DIAGNOSTIC;
    wire output_720_ref, saved_720_ref;
    wire [4: 0] active_flags;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] locks_ref;

    always @ (posedge FPGA_CLK1_50 or negedge ref_reset_n)
    if (! ref_reset_n) locks_ref <= 0;
    else locks_ref <= { locks_ref [1: 0], video_plls_locked };
    video_clock_control # (.FLAGS_WIDTH (5),.OUTPUT_SELECT (1)) clock_control (.clk (FPGA_CLK1_50),.reset_n (ref_reset_n),
    .plls_locked (locks_ref [2]),.mode_locked (DIAGNOSTIC ? 1'b1: mode_locked),.mode_flags (DIAGNOSTIC ? 5'd0: { MULTI_OUTPUT && output_720_ref, mode_flags }),
    .clock_enable,.select_ntsc,
    .ready (clock_ready),.active_flags);
    video_pixel_clocks # (.DIAGNOSTIC_CLOCK (DIAGNOSTIC)) clocks (.refclk (FPGA_CLK1_50),.reset (! hps_reset_n),
    .clock_enable,.select_ntsc,.pixel_clk,.locked (video_plls_locked),
    .mgmt_read,.mgmt_write,.mgmt_address,.mgmt_writedata,.mgmt_readdata,.mgmt_waitrequest);
    reset_release pix_reset (.clk (pixel_clk),.async_reset_n (global_reset_n),.reset_n (pixel_reset_n));
    wire hdmi_ready, hdmi_error;
    adv7513_setup # (.MULTI_OUTPUT (MULTI_OUTPUT)) hdmi_setup (.output_720 (active_flags [4]),.clk (FPGA_CLK1_50),
    .reset_n (ref_reset_n),.enable (clock_ready),
    .pal (active_flags [2]),.custom_timing (active_flags [3] && (! active_flags [2] || ! active_flags [1])),
    .interrupt_n (HDMI_TX_INT),.scl (HDMI_I2C_SCL),
    .sda (HDMI_I2C_SDA),.ready (hdmi_ready),.error (hdmi_error));
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] arm_mem, lock_cap, arm_cap;
    reg [2: 0] flags_cap_meta, flags_cap;
    wire [2: 0] capture_profile;
    video_capture_profile cap_profile (.control_flags (mode_flags),.capture_flags (capture_profile));

    always @ (posedge DDR3_CLK or negedge reset_n)
    if (! reset_n) arm_mem <= 0;
    else arm_mem <= { arm_mem [1: 0], boot_memory_ready };

    always @ (posedge c280 or negedge cap_reset_n) begin
        if (! cap_reset_n) begin
            lock_cap <= 0;
            arm_cap <= 0;
            flags_cap_meta <= 0;
            flags_cap <= 0;
        end
        else begin
            lock_cap <= { lock_cap [1: 0], mode_locked };
            arm_cap <= { arm_cap [1: 0], boot_memory_ready };
            flags_cap_meta <= capture_profile;
            flags_cap <= flags_cap_meta;
        end
    end
    wire [191: 0] cap_packet, mem_packet;
    wire cap_valid, cap_ready, packet_valid, packet_ready;
    wire [31: 0] rejected_fields;
    wire width_event;
    wire [47: 0] width_detail;
    wire show_commands_ref;
    wire hide_native_commands;
    wire diag_clear_ref, isevision_fb_clear_ref, isevision_fb_debug_ref;
    reg diag_clear_toggle;

    always @ (posedge FPGA_CLK1_50 or negedge ref_reset_n)
    if (! ref_reset_n) diag_clear_toggle <= 0;
    else if (diag_clear_ref) diag_clear_toggle <= ~ diag_clear_toggle;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] diag_clear_cap_sync, diag_clear_mem_sync;
    reg diag_clear_cap_seen, diag_clear_mem_seen;

    always @ (posedge c280 or negedge cap_reset_n)
    if (! cap_reset_n) begin
        diag_clear_cap_sync <= 0;
        diag_clear_cap_seen <= 0;
    end
    else begin
        diag_clear_cap_sync <= { diag_clear_cap_sync [1: 0], diag_clear_toggle };
        diag_clear_cap_seen <= diag_clear_cap_sync [2];
    end

    always @ (posedge DDR3_CLK or negedge reset_n)
    if (! reset_n) begin
        diag_clear_mem_sync <= 0;
        diag_clear_mem_seen <= 0;
    end
    else begin
        diag_clear_mem_sync <= { diag_clear_mem_sync [1: 0], diag_clear_toggle };
        diag_clear_mem_seen <= diag_clear_mem_sync [2];
    end
    wire diag_clear_cap = diag_clear_cap_sync [2] ^ diag_clear_cap_seen;
    wire diag_clear_mem = diag_clear_mem_sync [2] ^ diag_clear_mem_seen;
    wire [319: 0] capture_diag;

    wire [23: 0] capture_rgb;
    wire capture_transparent;
    wire capture_blank, capture_hs, capture_vs, capture_tag_hs, capture_frame_start;
    video_capture_inputs capture_inputs (.clk (c280),.reset_n (cap_reset_n),
    .pixelsw_n_in (GPIO_1 [23]),.transparent (capture_transparent),
    .rgb_in (amiga_rgb),.blank_in (amiga_blank),.hs_in (amiga_hs),.vs_in (amiga_vs),.tag_hs_in (field_hs),
    .rgb (capture_rgb),.blank (capture_blank),.hs (capture_hs),.vs (capture_vs),.tag_hs (capture_tag_hs),
    .frame_start (capture_frame_start));
    reg isevision_fb_clear_toggle;

    always @ (posedge FPGA_CLK1_50 or negedge ref_reset_n)
    if (! ref_reset_n) isevision_fb_clear_toggle <= 0;
    else if (isevision_fb_clear_ref) isevision_fb_clear_toggle <= ~ isevision_fb_clear_toggle;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] isevision_fb_clear_cap_sync;
    reg isevision_fb_clear_cap_seen;

    always @ (posedge c280 or negedge cap_reset_n)
    if (! cap_reset_n) begin
        isevision_fb_clear_cap_sync <= 0;
        isevision_fb_clear_cap_seen <= 0;
    end
    else begin
        isevision_fb_clear_cap_sync <= { isevision_fb_clear_cap_sync [1: 0], isevision_fb_clear_toggle };
        isevision_fb_clear_cap_seen <= isevision_fb_clear_cap_sync [2];
    end
    wire isevision_fb_clear_cap = isevision_fb_clear_cap_sync [2] ^ isevision_fb_clear_cap_seen;
    wire [959: 0] isevision_fb_status, title_status, ecs_title_status;
    wire ecs_control_valid;
    wire [255:0] ecs_control_status;
    wire [63:0] ecs_control_failure;
    wire [255:0] ecs_control_window;
    wire [7:0] ecs_window_status;
    wire [19: 0] ecs_control_word;
    wire [23: 0] ecs_rgb;
    wire ecs_hs, ecs_vs, ecs_ce, ecs_clock_good;
    wire ecs_reset_n = reset_n && detected_mem [3] && ! aga_mem [2];
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] ecs_choice_sync;

    always @ (posedge pixel_clk or negedge pixel_reset_n)
    if (! pixel_reset_n) ecs_choice_sync <= 0;
    else ecs_choice_sync <= { ecs_choice_sync [1: 0], detected_mem [3] && ! aga_mem [2] };
    wire sdk_display_active;
    generate if (ISEVISION_FB_SDK_ROWS == 0) begin: no_sdk_active
            assign sdk_display_active = 0;
        end
    endgenerate
    wire title_control_valid;
    wire [19: 0] title_control_word;
    generate if (! ISEVISION_FB_OBSERVER) begin: no_title_control
            // Inactive historical configuration removed; release scope retained.
        end
    endgenerate
    generate if (ISEVISION_FB_GAME_STREAM_TEST != 2) begin: no_title_status
            // Inactive historical configuration removed; release scope retained.
        end
    endgenerate
    wire [31: 0] isevision_fb_image_stream;
    wire isevision_fb_auto_clear;
    generate if (ISEVISION_FB_OBSERVER) begin: isevision_fb_probe
            wire trace_write;
            wire [10: 0] trace_address;
            wire [31: 0] trace_data;
            wire [319: 0] reject_status;
            wire [31: 0] redundant_bit_samples;
            wire [255: 0] control_status;
            wire [383: 0] payload_status;
            wire accepted_pulse;
            wire [19: 0] accepted_word;
            assign title_control_valid = accepted_pulse;
            assign title_control_word = accepted_word;
            if (ISEVISION_FB_FREE_IMAGE) begin: session_control
                // Inactive historical configuration removed; release scope retained.
            end else begin: no_session_control
                assign isevision_fb_auto_clear = 0;
            end
            isevision_fb_live_control # (.ENABLE_GAME_CONTROL (ISEVISION_FB_RAW_TRACE == 4)) live_control (.clk (c280),
            .reset_n (cap_reset_n),.clear (isevision_fb_clear_cap || isevision_fb_auto_clear),
            .rgb (capture_rgb),.hs (capture_hs),.vs (capture_vs),.status (control_status),.accepted_pulse,.accepted_word);
            if (ISEVISION_FB_GAME_CHECK) begin: upload_check
                if (ISEVISION_FB_GAME_CHECK == 3) begin: title_check
                    assign isevision_fb_status = title_status;
                end else begin
// Unreachable alternative removed from the fixed release configuration.
end
                assign ram_data = 0;
                assign reject_status = 0;
                assign trace_write = 0;
                assign trace_address = 0;
                assign trace_data = 0;
                assign isevision_fb_image_stream = 0;
                assign payload_status = 0;
                assign redundant_bit_samples = 0;
            end else begin
// Unreachable alternative removed from the fixed release configuration.
end
            wire read_send, read_busy, read_completed, read_valid;
            wire [11: 0] read_address, cap_address;
            wire [31: 0] read_data, ram_data;
            wire [10: 0] ram_address = cap_address - 12'd16;
            reg [2: 0] read_delay;

            always @ (posedge c280 or negedge cap_reset_n)
            if (! cap_reset_n) read_delay <= 0;
            else read_delay <= { read_delay [1: 0], read_valid };
            reg [31: 0] cap_data;

            always @ * begin
                case (cap_address)
                    0: cap_data = isevision_fb_status [0] ? 32'h4f505354: 0;
                    1: cap_data = 2;
                    2: cap_data = 2048;
                    3: cap_data = reject_status [63: 32];
                    4: cap_data = reject_status [127: 96];
                    5: cap_data = reject_status [95: 64];
                    6: cap_data = reject_status [159: 128];
                    7: cap_data = reject_status [191: 160];
                    8: cap_data = reject_status [223: 192];
                    9: cap_data = reject_status [255: 224];
                    10: cap_data = reject_status [287: 256];
                    11: cap_data = reject_status [319: 288];
                    12, 13, 14, 15: cap_data = 0;
                    default: cap_data = ({ 21'd0, ram_address } < reject_status [63: 32]) ? ram_data: 32'd0;
                endcase
            end
            cdc_mailbox # (.REQUEST_BITS (12),.REPLY_BITS (32)) trace_mailbox (
            .reset_n (global_reset_n),.source_clk (FPGA_CLK1_50),.destination_clk (c280),
            .send (read_send),.request (read_address),.busy (read_busy),.completed (read_completed),.reply (read_data),
            .destination_valid (read_valid),.destination_ready (1'b1),.destination_request (cap_address),
            .destination_done (read_delay [2]),.destination_reply (cap_data));
            isevision_fb_trace_sd trace_link (.clk (FPGA_CLK1_50),.reset_n (ref_reset_n),.request (trace_request),
            .allowed (aga_ref && startup_complete && ! settings_busy),.gpo (boot_gpo),.busy (trace_busy),.status (trace_status),
            .gpi (trace_gpi),
            .read_send,.read_address,.read_busy,.read_completed,.read_data);
            if (ISEVISION_FB_RAW_TRACE != 4 && ! ISEVISION_FB_GAME_CHECK) begin: single_trace_ram
                // Inactive historical configuration removed; release scope retained.
            end
        end else begin
// Unreachable alternative removed from the fixed release configuration.
end
    endgenerate
    amiga_capture_packets # (.USE_FRAME_PULSE (1)) capture (.frame_start (capture_frame_start),.diag_clear (diag_clear_cap),
    .diag_status (capture_diag),.clk (c280),.reset_n (cap_reset_n),
    .enabled (lock_cap [2] && arm_cap [2]),.transparent (capture_transparent),.rgb (capture_rgb),.blank (capture_blank),
    .hsync_n (capture_hs),.vsync_n (capture_vs),.mode_flags (flags_cap),
    .packet (cap_packet),.valid (cap_valid),.ready (cap_ready),.rejected_fields,.width_event,.width_detail);
    wire [31: 0] recovery_episodes, recovery_successes, recovery_streak;
    capture_recovery_monitor recovery_monitor (.clk (c280),.reset_n (cap_reset_n),.clear (diag_clear_cap),
    .rejected_fields,.valid (cap_valid),.ready (cap_ready),.packet (cap_packet),
    .episodes (recovery_episodes),.recoveries (recovery_successes),.streak (recovery_streak));
    wire [191: 0] tagged_packet, raw_mem_packet;
    wire raw_packet_valid, raw_packet_ready;
    video_field_tags # (.SWAP_FIELDS (WEAVE_SWAP_FIELDS),.PAL_SWAP_FIELDS (WEAVE_PAL_SWAP_FIELDS)) field_tags (
    .clk (c280),.reset_n (cap_reset_n),.hsync_n (capture_tag_hs),.vsync_n (capture_vs),
    .packet (cap_packet),.tagged_packet);
    wire [191: 0] legacy_packet;
    wire legacy_valid, legacy_ready;
    wire [351: 0] legacy_diag;
    reg [2: 0] legacy_mode_meta, legacy_mode_sync;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] legacy_lock;

    always @ (posedge DDR3_CLK or negedge reset_n)
    if (! reset_n) begin
        legacy_mode_meta <= 0;
        legacy_mode_sync <= 0;
        legacy_lock <= 0;
    end
    else begin
        legacy_mode_meta <= { pal, 1'b0, interlaced };
        legacy_mode_sync <= legacy_mode_meta;
        legacy_lock <= { legacy_lock [1: 0], mode_locked && ! high_scan && ! highgfx };
    end
    legacy_frontend legacy_front (.clk (DDR3_CLK),.reset_n (reset_n),
    .enabled (detected_mem [3] && ! aga_mem [2] && legacy_lock [2] && arm_mem [2]),
    .clear (diag_clear_mem),.mode_flags (legacy_mode_sync),
    .rgb_in ({ amiga_rgb [23: 20], amiga_rgb [15: 12], amiga_rgb [7: 4] }),
    .hs_in (amiga_hs),.vs_in (amiga_vs_raw),.cdac_in (GPIO_1 [18]),.pixelsw_in (GPIO_1 [23]),
    .isevision_fb_rgb (ecs_rgb),.isevision_fb_hs (ecs_hs),.isevision_fb_vs (ecs_vs),.isevision_fb_ce (ecs_ce),
    .isevision_fb_clock_good (ecs_clock_good),
    .packet (legacy_packet),.valid (legacy_valid),.ready (legacy_ready),.diagnostics (legacy_diag));
    ecs_isevision_fb_live_control # (.ENABLE_GAME_CONTROL (1)) ecs_control (.clk (DDR3_CLK),.reset_n (ecs_reset_n),
    .sample_ce (ecs_ce),.clear (diag_clear_mem),.hs (ecs_hs),.vs (ecs_vs),.rgb (ecs_rgb),
    .accepted_pulse (ecs_control_valid),.accepted_word (ecs_control_word),
    .failure_sample (ecs_control_failure),.sample_window (ecs_control_window),
    .window_status (ecs_window_status),.status (ecs_control_status));
    assign mem_packet = aga_mem [2] ? raw_mem_packet: legacy_packet;
    assign packet_valid = detected_mem [3] && (aga_mem [2] ? raw_packet_valid: legacy_valid);
    assign raw_packet_ready = packet_ready && detected_mem [3] && aga_mem [2];
    assign legacy_ready = packet_ready && detected_mem [3] && ! aga_mem [2];
    capture_fifo fifo (.reset_n (global_reset_n),.write_clk (c280),.read_clk (DDR3_CLK),
    .write_data (tagged_packet),.write_valid (cap_valid),.write_ready (cap_ready),
    .read_data (raw_mem_packet),.read_valid (raw_packet_valid),.read_ready (raw_packet_ready));
    wire cmd_valid, cmd_write, cmd_ready, done, error, write_valid, write_ready, read_valid, read_ready;
    wire [31: 0] cmd_address;
    wire [8: 0] cmd_beats;
    wire [127: 0] write_data, read_data;
    wire [15: 0] write_byteenable;
    wire request_valid, request_ready, request_done, frame_valid, line_valid, memory_fault;
    localparam DISPLAY_ROW_BITS = WEAVE_ENABLE ? 11: 10;
    wire [DISPLAY_ROW_BITS + 1: 0] destination_request;
    wire [11: 0] frame_width;
    wire [10: 0] frame_height;
    wire [2: 0] frame_flags;
    wire line_write;
    wire [9: 0] line_address;
    wire [127: 0] line_data;
    wire [3: 0] bloom_status_mem;
    wire bloom_controls_busy, bloom_controls_valid;
    wire [4: 0] bloom_controls_request;
    reg [4: 0] bloom_controls_mem;
    // Menu controls cross as one coherent bundle. The mailbox keeps values
    // stable until the memory domain has accepted this settings snapshot.
    cdc_mailbox # (.REQUEST_BITS (5),.REPLY_BITS (1)) bloom_controls_mailbox (
    .reset_n (global_reset_n),.source_clk (FPGA_CLK1_50),.destination_clk (DDR3_CLK),
    .send (BLOOM_ADJUST && ! bloom_controls_busy),.request ({ bloom_threshold_ref, bloom_strength_ref, logo_enabled_ref }),
    .busy (bloom_controls_busy),.completed (),.reply (),.destination_valid (bloom_controls_valid),.destination_ready (1'b1),
    .destination_request (bloom_controls_request),.destination_done (1'b1),.destination_reply (1'b0));

    always @ (posedge DDR3_CLK or negedge reset_n) begin
        if (! reset_n) bloom_controls_mem <= 5'b01010;
        else if (bloom_controls_valid) bloom_controls_mem <= bloom_controls_request;
    end
    wire bloom_pixel_used;
    wire bloom_write, bloom_line_valid, bloom_native_mem;
    wire [9: 0] bloom_address;
    wire [95: 0] bloom_data;
    (* preserve, altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED; -name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [1: 0] bloom_enable_mem, bloom_isevision_fb_mem, bloom_buffer_mem;

    always @ (posedge DDR3_CLK or negedge reset_n) begin
        if (! reset_n) begin
            bloom_enable_mem <= 0;
            bloom_isevision_fb_mem <= 0;
            bloom_buffer_mem <= 0;
        end
        else begin
            bloom_buffer_mem <= { bloom_buffer_mem [0], bloom_buffer_ref };
            bloom_enable_mem <= { bloom_enable_mem [0], logo_enabled_ref };
            bloom_isevision_fb_mem <= { bloom_isevision_fb_mem [0], command_stream_active };
        end
    end
    generate if (! BLOOM_BUILD) begin: no_bloom_memory
            // Inactive historical configuration removed; release scope retained.
        end
    endgenerate
    generate if (BLOOM_BUILD && WEAVE_ENABLE) begin: rolling_bloom_memory
            video_memory_rolling_bloom # (.ADJUSTABLE (BLOOM_ADJUST),.DIAGNOSTIC (BLOOM_DIAGNOSTIC),.ROW_BITS (11),
            .MAX_FIELD_ROWS (540)) engine (.clk (DDR3_CLK),.reset_n,.memory_ready (arm_mem [2]),
            .bloom_strength (bloom_controls_mem [2: 1]),.bloom_threshold (bloom_controls_mem [4: 3]),.bloom_native_test (bloom_native_mem),
            .buffer_test (bloom_buffer_mem [1]),.bloom_status (bloom_status_mem),.bloom_enable ((BLOOM_ADJUST ? bloom_controls_mem [0]: bloom_enable_mem [1]) && ! bloom_isevision_fb_mem [1]),
            .bloom_write,.bloom_address,.bloom_data,.bloom_line_valid,
            .published (published_mem),.selected (selected_mem),
            .packet (mem_packet),.packet_valid,.packet_ready,.request_valid,
            .request_frame (destination_request [12]),.request_bank (destination_request [11]),
            .request_row (destination_request [10: 0]),.request_ready,.request_done,
            .frame_valid,.frame_width,.frame_height,.frame_flags,.line_write,.line_address,
            .line_data,.line_valid,.fault (memory_fault),
            .cmd_valid,.cmd_write,.cmd_address,.cmd_beats,.cmd_ready,.done,.error,
            .write_data,.write_byteenable,.write_valid,.write_ready,.read_data,.read_valid,.read_ready);
        end else begin
// Unreachable alternative removed from the fixed release configuration.
end
    endgenerate
    wire [25: 0] ddr3_avl_addr;
    wire [8: 0] ddr3_avl_size;
    wire [127: 0] ddr3_avl_wdata, ddr3_avl_rdata;
    wire [15: 0] ddr3_byteenable;
    wire ddr3_avl_read_req, ddr3_avl_write_req, ddr3_avl_ready, ddr3_avl_rdata_valid;
    wire [959: 0] isevision_fb_ddr_status;
    wire [10: 0] shared_x, shared_y, shared_origin_x, shared_origin_y;
    wire shared_visible, shared_geometry_valid, shared_native_valid;
    wire shared_left_transparent, shared_right_transparent;
    wire [23: 0] shared_left, shared_right;
    wire [7: 0] shared_weight;
    generate if (! (WEAVE_ENABLE && HORIZONTAL_FILTER && ! INTEGER_SCALE_TEST)) begin: no_shared_coordinates
            // Inactive historical configuration removed; release scope retained.
        end
    endgenerate
    wire [23: 0] ddr_display_rgb;
    wire ddr_display_mask, ddr_requires_transparency;
    wire [63: 0] display_memory_status;
    wire [31: 0] display_underruns;
    // Persistent framebuffer memory shares the DDR transport with Amiga video.
    // The active initialization sequence remains part of normal startup.
    generate if (ISEVISION_FB_DDR_TEST) begin: isevision_fb_ddr_integration
            wire o_valid, o_write, o_ready, o_done, o_error, o_wvalid, o_wready, o_rvalid, o_rready;
            wire [31: 0] o_address;
            wire [8: 0] o_beats;
            wire [127: 0] o_wdata, o_rdata;
            wire [15: 0] o_mask;
            wire m_valid, m_write, m_ready, m_done, m_error, m_wvalid, m_wready, m_rvalid, m_rready;
            wire [31: 0] m_address;
            wire [8: 0] m_beats;
            wire [127: 0] m_wdata, m_rdata;
            wire [15: 0] m_mask;
            wire [31: 0] video_commands, isevision_fb_commands, rejected_commands;
            wire [255: 0] test_status;
            if (ISEVISION_FB_DISPLAY_TEST) begin: display_test
                wire init_valid, init_write, init_ready, init_done, init_error, init_wvalid, init_wready, init_rvalid, init_rready;
                wire [31: 0] init_address;
                wire [8: 0] init_beats;
                wire [127: 0] init_wdata;
                wire [15: 0] init_mask;
                wire published = test_status [3];
                isevision_fb_ddr_selftest # (.DISPLAY_PATTERN (1)) initializer (.clk (DDR3_CLK),.reset_n,.memory_ready (arm_mem [2]),
                .cmd_valid (init_valid),.cmd_write (init_write),.cmd_address (init_address),.cmd_beats (init_beats),
                .cmd_ready (init_ready),.done (init_done),.error (init_error),
                .write_data (init_wdata),.write_byteenable (init_mask),.write_valid (init_wvalid),.write_ready (init_wready),
                .read_data (o_rdata),.read_valid (init_rvalid),.read_ready (init_rready),.status (test_status));
                assign display_memory_status = { lines_bad, lines_ok };
                wire r_valid, r_write, r_ready, r_done, r_error, r_rready;
                wire [31: 0] r_address;
                wire [8: 0] r_beats;
                assign o_valid = published ? r_valid: init_valid;
                assign o_write = published ? r_write: init_write;
                assign o_address = published ? r_address: init_address;
                assign o_beats = published ? r_beats: init_beats;
                wire [127: 0] game_wdata;
                wire [15: 0] game_wmask;
                wire game_wvalid;
                assign o_wdata = published ? game_wdata: init_wdata;
                assign o_mask = published ? game_wmask: init_mask;
                assign o_wvalid = published ? game_wvalid: init_wvalid;
                assign o_rready = published ? r_rready: init_rready;
                assign init_ready = ! published && o_ready;
                assign init_done = ! published && o_done;
                assign init_error = ! published && o_error;
                assign init_wready = ! published && o_wready;
                assign init_rvalid = ! published && o_rvalid;
                assign r_ready = published && o_ready;
                assign r_done = published && o_done;
                assign r_error = published && o_error;
                wire [31: 0] lines_ok, lines_bad;
                if (ISEVISION_FB_GAME_STREAM_TEST) begin: game_stream
                    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] init_cap;

                    always @ (posedge c280 or negedge cap_reset_n) if (! cap_reset_n) init_cap <= 0;
                    else init_cap <= { init_cap [1: 0], published };
                    wire es, eb, ef, eg, er, edone, efailed, esourcefault;
                    wire [2: 0] ekind;
                    wire [19: 0] ec;
                    wire [16: 0] ebase;
                    wire [7: 0] edata;
                    wire gs, gb, gf, gg, gr, gdone, gfailed, gsourcefault, gfault;
                    wire [2: 0] gkind;
                    wire [19: 0] gc;
                    wire [16: 0] gbase;
                    wire [7: 0] gd;
                    wire gv, gw, gready, gdone_mem, gerror, gwv, gwr, grv, grr;
                    wire [31: 0] ga;
                    wire [8: 0] gbeats;
                    wire [127: 0] gwd;
                    wire [15: 0] gm;
                    if (ISEVISION_FB_GAME_STREAM_TEST == 2) begin: live_title
                        (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] title_mem_fault_sync;

                        always @ (posedge c280 or negedge cap_reset_n) if (! cap_reset_n) title_mem_fault_sync <= 0;
                        else title_mem_fault_sync <= { title_mem_fault_sync [1: 0], gfault };
                        // One canonical source; this board revision qualifies the captured game timing.
                        wire [31: 0] blocks, rejects, overruns, delivered;
                        wire [4: 0] queued;
                        wire capture_fault;
                        wire [255: 0] capture_diagnostics;
                        wire [8: 0] auxiliary;
                        wire [31: 0] auxiliary_count;
                        isevision_fb_protocol_source # (.AUTO_HORIZONTAL (0),.PAD_IMAGE_TAIL (2)) source (
                        .clk (c280),.reset_n (cap_reset_n && init_cap [2]),.hs (capture_hs),.vs (capture_vs),.rgb (capture_rgb),
                        .control_valid (title_control_valid),.control_word (title_control_word),
                        .timing_verified (1'b1),.register_x (16'd337),.image_x (16'd285),.image_first_row (16'd7),
                        .copro_first_row (16'd4),.image_rows (9'd236),.image_bytes (9'd368),.payload_byte_origin (9'd0),
                        .start (gs),.byte_valid (gb),.finish (gf),.good (gg),.kind (gkind),.command (gc),.row_base (gbase),
                        .row_bytes (),.data (gd),
                        .ready (gr),.source_done (gdone),.source_failed (gfailed || title_mem_fault_sync [2]),.source_fault (gsourcefault),
                        .diagnostics (capture_diagnostics),.fault (capture_fault),.register_blocks (blocks),.rejected (rejects),
                        .overruns,.delivered,
                        .auxiliary_valid (),.auxiliary_value (auxiliary),.auxiliary_count,.queued);
                        assign title_status = { 384'd0, capture_diagnostics, 32'h50525436, auxiliary_count, 23'd0, auxiliary, delivered, overruns, rejects, blocks,
                        27'd0, queued, 31'd0, capture_fault, 31'd0, title_mem_fault_sync [2] };

                        wire [31: 0] eblocks, erejects, eoverruns, edelivered, eaux_count;
                        wire [4: 0] equeued;
                        wire ecapture_fault;
                        wire [255: 0] ecapture_diagnostics;
                        wire [8: 0] eaux;
                        // Acquire each command row from its blue-LSB synchronization marker,
                        // avoiding a board-specific offset from sampled HS to the payload.
                        ecs_isevision_fb_protocol_source # (.AUTO_HORIZONTAL (1),.PAD_IMAGE_TAIL (2)) ecs_source (
                        .clk (DDR3_CLK),.reset_n (ecs_reset_n && published),.sample_ce (ecs_ce),.hs (ecs_hs),.vs (ecs_vs),
                        .rgb (ecs_rgb),
                        .control_valid (ecs_control_valid),.control_word (ecs_control_word),
                        .timing_verified (ecs_clock_good),.register_x (16'd337),.image_x (16'd285),.image_first_row (16'd7),
                        .copro_first_row (16'd4),.image_rows (9'd236),.image_bytes (9'd368),.payload_byte_origin (9'd0),
                        .start (es),.byte_valid (eb),.finish (ef),.good (eg),.kind (ekind),.command (ec),.row_base (ebase),
                        .row_bytes (),.data (edata),
                        .ready (er),.source_done (edone),.source_failed (efailed || gfault),.source_fault (esourcefault),
                        .diagnostics (ecapture_diagnostics),.fault (ecapture_fault),.register_blocks (eblocks),.rejected (erejects),
                        .overruns (eoverruns),.delivered (edelivered),
                        .auxiliary_valid (),.auxiliary_value (eaux),.auxiliary_count (eaux_count),.queued (equeued));
                        // ECD4 extends the existing overlay; no capture/decoder decisions use it.
                        // Flags[7:0]: initializer status; [8]: memory ready;
                        // [9]: ECS reset released; [10]: source clock good;
                        // [11]: selected ECS; [12]: memory initialized.
                        // [23:16]: frozen trace flag and post-trigger sample count.
                        wire [31:0] ecs_input_flags = {8'd0, ecs_window_status, 3'd0, published,
                            (detected_mem[3] && !aga_mem[2]), ecs_clock_good,
                            ecs_reset_n, arm_mem[2], test_status[7:0]};
                        assign ecs_title_status = {32'h45434434, ecs_input_flags,
                            ecs_control_failure, ecs_control_status, ecs_control_window, 32'h50525436, eaux_count, 23'd0, eaux, edelivered, eoverruns, erejects, eblocks,
                        27'd0, equeued, 31'd0, ecapture_fault, 31'd0, gfault };

                    end else begin
// Unreachable alternative removed from the fixed release configuration.
end
                    // A complete initial CoPro packet selects the established display policy.
                    // This is a rendering preset, not a second protocol receiver.
                    reg [9: 0] policy_count;
                    reg policy_collect;
                    reg [16: 0] policy_address;
                    reg title_policy;

                    always @ (posedge c280 or negedge cap_reset_n) begin
                        if (! cap_reset_n) begin
                            policy_count <= 0;
                            policy_collect <= 0;
                            policy_address <= 0;
                            title_policy <= 1;
                        end
                        else begin
                            if (gs) begin
                                policy_count <= 0;
                                policy_collect <= gkind == 1 && gc [5];
                            end
                            if (gb && policy_collect) begin
                                policy_count <= policy_count + 1'b1;
                                if (policy_count >= 291 && policy_count < 294) policy_address <= { policy_address [8: 0], gd };
                            end
                            if (gf && policy_collect) begin
                                policy_collect <= 0;
                                if (gg && policy_count == 294) begin
                                    if (policy_address == 17'h1fe8e) title_policy <= 1;
                                    else if (policy_address == 17'h1fe8d) title_policy <= 0;
                                end
                            end
                        end
                    end
                    reg [9: 0] ecs_policy_count;
                    reg ecs_policy_collect;
                    reg [16: 0] ecs_policy_address;
                    reg ecs_title_policy;

                    always @ (posedge DDR3_CLK or negedge ecs_reset_n) begin
                        if (! ecs_reset_n) begin
                            ecs_policy_count <= 0;
                            ecs_policy_collect <= 0;
                            ecs_policy_address <= 0;
                            ecs_title_policy <= 1;
                        end
                        else begin
                            if (es) begin
                                ecs_policy_count <= 0;
                                ecs_policy_collect <= ekind == 1 && ec [5];
                            end
                            if (eb && ecs_policy_collect) begin
                                ecs_policy_count <= ecs_policy_count + 1'b1;
                                if (ecs_policy_count >= 291 && ecs_policy_count < 294) ecs_policy_address <= { ecs_policy_address [8: 0], edata };
                            end
                            if (ef && ecs_policy_collect) begin
                                ecs_policy_collect <= 0;
                                if (eg && ecs_policy_count == 294) begin
                                    if (ecs_policy_address == 17'h1fe8e) ecs_title_policy <= 1;
                                    else if (ecs_policy_address == 17'h1fe8d) ecs_title_policy <= 0;
                                end
                            end
                        end
                    end
                    (* preserve, altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED; -name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [2: 0] ecs_policy_sync;

                    always @ (posedge pixel_clk or negedge pixel_reset_n)
                    if (! pixel_reset_n) ecs_policy_sync <= 3'b111;
                    else ecs_policy_sync <= { ecs_policy_sync [1: 0], ecs_title_policy };
                    wire selected_title_policy = ecs_choice_sync [2] ? ecs_policy_sync [2]: title_policy_sync [2];
                    (* preserve, altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED; -name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [2: 0] title_policy_sync;

                    always @ (posedge pixel_clk or negedge pixel_reset_n)
                    if (! pixel_reset_n) title_policy_sync <= 3'b111;
                    else title_policy_sync <= { title_policy_sync [1: 0], title_policy };
                    isevision_fb_protocol_pipeline # (.ECS_INPUT (1),.COMPOSE_PIPELINE (POST_COMPOSE_BLOOM),.SNAPSHOT_DISPLAY (1),
                    .SUPPORT_PANORAMA (1),.CAPTURE_FAST_READ (1),.CAPTURE_RELEASE_AFTER_COPY (1)) pipeline (.row_bytes (9'd368),
                    .display_pairs (9'd368),.display_rows (9'd236),
                    .display_panorama_compatibility (! selected_title_policy),.display_first_copro (selected_title_policy ? 9'd2: 9'd0),
                    .display_left_pairs (selected_title_policy ? 9'd1: 9'd0),.reset_n (global_reset_n),.capture_clk (c280),
                    .memory_clk (DDR3_CLK),.pixel_clk,
                    .ecs_selected (detected_mem [3] && ! aga_mem [2]),.ecs_start (es),.ecs_byte_valid (eb),.ecs_finish (ef),
                    .ecs_good (eg),
                    .ecs_kind (ekind),.ecs_command (ec),.ecs_base (ebase),.ecs_data (edata),.ecs_ready (er),.ecs_done (edone),
                    .ecs_failed (efailed),.ecs_fault (esourcefault),
                    .start (gs),.kind (gkind),.command (gc),.row_base (gbase),.ready (gr),.byte_valid (gb),.data (gd),
                    .finish (gf),.good (gg),
                    .source_fault (gsourcefault),.source_done (gdone),.source_failed (gfailed),.rejected (),.memory_ready (published),
                    .memory_initialized (published),
                    .source_x (shared_x),.source_y (shared_y),.isevision_fb_origin_x (shared_origin_x),.isevision_fb_origin_y (shared_origin_y),
                    .source_visible (shared_visible),.isevision_fb_geometry_valid (shared_geometry_valid),.ecs_capture (ecs_choice_sync [2]),.hide_commands (command_stream_active && ! menu_reply [28]),
                    .native_left_transparent (shared_left_transparent),.native_right_transparent (shared_right_transparent),
                    .native_left (shared_left),.native_right (shared_right),.native_weight (shared_weight),.native_valid (shared_native_valid),
                    .frame_start,.output_720,.raw_de,.x,.y,.rgb (ddr_display_rgb),.mask (ddr_display_mask),.requires_transparency (ddr_requires_transparency),
                    .underruns (display_underruns),
                    .fault (gfault),.generation (),.completed_lines (lines_ok),.failed_lines (lines_bad),
                    .cmd_valid (r_valid),.cmd_write (r_write),.cmd_address (r_address),.cmd_beats (r_beats),.cmd_ready (r_ready),
                    .done (r_done),.error (r_error),
                    .write_data (gwd),.write_byteenable (gm),.write_valid (gwv),.write_ready (published && o_wready),
                    .read_data (o_rdata),.read_valid (published && o_rvalid),.read_ready (r_rready));
                    assign game_wdata = gwd;
                    assign game_wmask = gm;
                    assign game_wvalid = gwv;
                end else begin
// Unreachable alternative removed from the fixed release configuration.
end
            end else begin
// Unreachable alternative removed from the fixed release configuration.
end
            isevision_fb_ddr_arbiter # (.VIDEO_LIMIT (WEAVE_ENABLE ? 32'h33000000: 32'h32000000)) arbiter_i (.clk (DDR3_CLK),
            .reset_n,
            .c_valid ({ o_valid, cmd_valid }),.c_write ({ o_write, cmd_write }),.c_ready ({ o_ready, cmd_ready }),
            .c_done ({ o_done, done }),.c_error ({ o_error, error }),
            .c_address ({ o_address, cmd_address }),.c_beats ({ o_beats, cmd_beats }),.c_wdata ({ o_wdata, write_data }),
            .c_mask ({ o_mask, write_byteenable }),
            .c_wvalid ({ o_wvalid, write_valid }),.c_wready ({ o_wready, write_ready }),.c_rdata ({ o_rdata, read_data }),
            .c_rvalid ({ o_rvalid, read_valid }),.c_rready ({ o_rready, read_ready }),
            .cmd_valid (m_valid),.cmd_write (m_write),.cmd_address (m_address),.cmd_beats (m_beats),.cmd_ready (m_ready),
            .done (m_done),.error (m_error),
            .write_data (m_wdata),.write_byteenable (m_mask),.write_valid (m_wvalid),.write_ready (m_wready),
            .read_data (m_rdata),.read_valid (m_rvalid),.read_ready (m_rready),
            .video_commands,.isevision_fb_commands,.rejected_commands);
            hps_memory_port # (.LIMIT (32'h33180000)) memory (.clk (DDR3_CLK),.reset_n,.memory_ready (arm_mem [2]),
            .cmd_valid (m_valid),.cmd_write (m_write),.cmd_address (m_address),.cmd_beats (m_beats),.cmd_ready (m_ready),
            .done (m_done),.error (m_error),
            .write_data (m_wdata),.write_byteenable (m_mask),.write_valid (m_wvalid),.write_ready (m_wready),
            .read_data (m_rdata),.read_valid (m_rvalid),.read_ready (m_rready),
            .av_address (ddr3_avl_addr),.av_burstcount (ddr3_avl_size),.av_writedata (ddr3_avl_wdata),.av_byteenable (ddr3_byteenable),
            .av_read (ddr3_avl_read_req),.av_write (ddr3_avl_write_req),.av_waitrequest (ddr3_avl_ready),.av_readdata (ddr3_avl_rdata),
            .av_readdatavalid (ddr3_avl_rdata_valid));
            assign isevision_fb_ddr_status = { 448'd0, display_memory_status, 31'd0, memory_fault, 32'h33180000, 32'h33000000, rejected_commands, isevision_fb_commands, video_commands, test_status };
        end else begin
// Unreachable alternative removed from the fixed release configuration.
end
    endgenerate
    wire send, busy, completed;
    wire [DISPLAY_ROW_BITS + 1: 0] request;
    wire [27: 0] reply;
    wire bloom_reply, bloom_native_reply;
    cdc_mailbox # (.REQUEST_BITS (DISPLAY_ROW_BITS + 2),.REPLY_BITS (30)) mailbox (.reset_n (global_reset_n),
    .source_clk (pixel_clk),.destination_clk (DDR3_CLK),
    .send,.request,.busy,.completed,.reply ({ bloom_native_reply, bloom_reply, reply }),.destination_valid (request_valid),
    .destination_ready (request_ready),.destination_request,.destination_done (request_done),
    .destination_reply ({ bloom_native_mem, bloom_line_valid, frame_valid, line_valid, frame_width, frame_height, frame_flags }));
    wire [95: 0] bloom_current, bloom_next;
    generate if (BLOOM_BUILD) begin: bloom_buffers
            bloom_line_buffer_pair line_buffer (.mem_clk (DDR3_CLK),.write_enable (bloom_write),.write_address (bloom_address),
            .write_data (bloom_data),
            .pixel_clk,.read_address (buffer_address),.read_data (bloom_current),.next_data (bloom_next));
        end else begin
            // Inactive historical configuration removed; release scope retained.
        end
    endgenerate
    wire [9: 0] buffer_address;
    wire [127: 0] buffer_data, buffer_next_data;
    generate if (WEAVE_ENABLE && HORIZONTAL_FILTER && ! INTEGER_SCALE_TEST) begin: filter_buffers
            video_line_buffer_pair line_buffer (.mem_clk (DDR3_CLK),.write_enable (line_write),
            .write_address (line_address),.write_data (line_data),.pixel_clk,
            .read_address (buffer_address),.read_data (buffer_data),.next_data (buffer_next_data));
        end else begin
// Unreachable alternative removed from the fixed release configuration.
end
    endgenerate
    // These are CDC synchronizers, never RAM-based shift registers.
    (* preserve, altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED; -name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *) reg [2: 0] ready_pix, lock_pix, bars_pix;
    reg [4: 0] flags_pix_meta, flags_pix;
    wire output_720 = MULTI_OUTPUT && flags_pix [4];
    // Same second-stage latency as flags_pix, but dedicated physical drivers.
    (* preserve, altera_attribute = "-name DONT_MERGE_REGISTER ON" *) reg output_mode_scaler, output_mode_refresh;

    always @ (posedge pixel_clk or negedge pixel_reset_n)
    if (! pixel_reset_n) begin
        output_mode_scaler <= 0;
        output_mode_refresh <= 0;
    end
    else begin
        output_mode_scaler <= flags_pix_meta [4];
        output_mode_refresh <= flags_pix_meta [4];
    end
    wire scaler_720 = MULTI_OUTPUT && output_mode_scaler;
    wire refresh_720 = MULTI_OUTPUT && output_mode_refresh;
    wire [2: 0] pixel_profile;
    video_capture_profile pix_profile (.control_flags (flags_pix [3: 0]),.capture_flags (pixel_profile));

    always @ (posedge pixel_clk or negedge pixel_reset_n) begin
        if (! pixel_reset_n) begin
            ready_pix <= 0;
            lock_pix <= 0;
            bars_pix <= 0;
            flags_pix_meta <= 4;
            flags_pix <= 4;
        end
        else begin
            ready_pix <= { ready_pix [1: 0], clock_ready && hdmi_ready && (rate_run || boot_test_bars || ! WEAVE_ENABLE) };
            lock_pix <= { lock_pix [1: 0], mode_locked };
            bars_pix <= { bars_pix [1: 0], boot_test_bars };
            // Source metadata stays independent of the diagnostic fixed output profile.
            flags_pix_meta <= DIAGNOSTIC ? mode_flags: active_flags;
            flags_pix <= flags_pix_meta;
        end
    end
    wire [11: 0] x, y;
    wire raw_de, raw_hs, raw_vs, frame_start;
    video_timing timing (.pixel_clk,.reset_n (pixel_reset_n),.enable (ready_pix [2]),
    .h_active (output_720 ? 12'd1280: 12'd1920),.h_front (output_720 ? (flags_pix [3: 1] == 3'b110 ? 12'd1310: flags_pix [2] ? 12'd440: flags_pix [3] ? (flags_pix [1] ? 12'd260: 12'd560): 12'd110): DIAGNOSTIC ? 12'd88: flags_pix [3: 1] == 3'b110 ? 12'd1688: (flags_pix [2] ? 12'd528: (flags_pix [3] ? (flags_pix [1] ? 12'd288: 12'd688): 12'd88))),
    .h_sync (output_720 ? 12'd40: 12'd44),.h_back (output_720 ? 12'd220: 12'd148),
    .v_active (output_720 ? 12'd720: 12'd1080),.v_front (output_720 ? 12'd5: 12'd4),.v_sync (12'd5),
    .v_back (output_720 ? 12'd20: 12'd36),
    .x,.y,.de (raw_de),.hsync (raw_hs),.vsync (raw_vs),.frame_start);
    wire menu_short, menu_long, menu_open_ref, integer_ref, diagnostics_ref, refresh_ref;
    wire [2: 0] menu_sub_ref;
    wire [1: 0] corner_ref;
    wire [2: 0] menu_sel_ref;
    wire [1: 0] pixel_width_ref;
    video_menu_button menu_button (.clk (FPGA_CLK1_50),.reset_n (ref_reset_n),.button_n (MENU_BUTTON_N),
    .short_press (menu_short),.long_press (menu_long));
    wire logo_enabled_ref, startup_complete, bloom_buffer_ref;
    wire settings_busy, settings_apply, settings_load, settings_save;
    wire [8 + (BLOOM_ADJUST ? 5: 0): 0] settings_loaded;
    wire [1: 0] bloom_strength_ref, bloom_threshold_ref;
    wire [3: 0] settings_status;
    video_settings_link # (.BLOOM_SETTINGS (BLOOM_ADJUST),.EXTENDED (MULTI_OUTPUT),.SPLASH_SETTINGS (MULTI_OUTPUT)) settings_link (.clk (FPGA_CLK1_50),
    .reset_n (ref_reset_n),.gpo (boot_gpo),
    .load_request (settings_load),.save_request (settings_save),
    .settings ({ (BLOOM_ADJUST ? { bloom_threshold_ref, bloom_strength_ref, logo_enabled_ref }: 5'd0), (BLOOM_BUILD ? 1'b1: ! logo_enabled_ref), saved_720_ref, diagnostics_ref, refresh_ref, corner_ref, integer_ref, pixel_width_ref }),
    .gpi (normal_settings_gpi),.busy (settings_busy),.status (settings_status),
    .startup_complete,.apply_settings (settings_apply),.loaded_settings (settings_loaded));
    wire [7: 0] countdown_ref;
    video_menu_control # (.BLOOM_ADJUST (BLOOM_ADJUST),.BLOOM_DIAGNOSTIC (BLOOM_DIAGNOSTIC),.BLOOM_CONTROL (BLOOM_BUILD),
    .ISEVISION_FB_OBSERVER (ISEVISION_FB_OBSERVER),.MULTI_OUTPUT (MULTI_OUTPUT)) menu_control (.bloom_strength (bloom_strength_ref),
    .bloom_threshold (bloom_threshold_ref),.bloom_buffer_test (bloom_buffer_ref),.show_commands (show_commands_ref),
    .trace_busy (trace_busy || settings_busy || ! startup_complete),.trace_request,.isevision_fb_clear (isevision_fb_clear_ref),
    .isevision_fb_debug (isevision_fb_debug_ref),.diag_clear (diag_clear_ref),.logo_enabled (logo_enabled_ref),
    .countdown_bcd (countdown_ref),.output_720 (output_720_ref),.saved_720 (saved_720_ref),.settings_busy (settings_busy || trace_busy),
    .apply_settings (settings_apply),.loaded_settings (settings_loaded),
    .load_request (settings_load),.save_request (settings_save),.clk (FPGA_CLK1_50),.reset_n (ref_reset_n),
    .short_press (menu_short),.long_press (menu_long),.opened (menu_open_ref),.submenu (menu_sub_ref),
    .selected (menu_sel_ref),.integer_mode (integer_ref),.pixel_width (pixel_width_ref),
    .diagnostics (diagnostics_ref),.refresh_counter (refresh_ref),.counter_corner (corner_ref));
    wire menu_busy;
    wire [32: 0] menu_reply;
    cdc_mailbox # (.REQUEST_BITS (1),.REPLY_BITS (33)) menu_mailbox (
    .reset_n (global_reset_n),.source_clk (pixel_clk),.destination_clk (FPGA_CLK1_50),
    .send (frame_start && ! menu_busy),.request (1'b0),.busy (menu_busy),.completed (),.reply (menu_reply),
    .destination_valid (),.destination_ready (1'b1),.destination_request (),.destination_done (1'b1),
    .destination_reply ({ bloom_threshold_ref, bloom_strength_ref, show_commands_ref, isevision_fb_debug_ref, logo_enabled_ref, countdown_ref, menu_sub_ref [2], (menu_sub_ref == 6 ? trace_status: settings_status), diagnostics_ref, refresh_ref, corner_ref, menu_open_ref, menu_sub_ref [1: 0], menu_sel_ref, integer_ref, pixel_width_ref }));
    wire [23: 0] menu_rgb;
    wire menu_mask;
    wire bloom_status_busy;
    wire [3: 0] bloom_status_reply;
    reg bloom_seen, bloom_seen_frame;

    always @ (posedge pixel_clk or negedge pixel_reset_n) begin
        if (! pixel_reset_n) begin
            bloom_seen <= 0;
            bloom_seen_frame <= 0;
        end
        else if (frame_start) begin
            bloom_seen_frame <= bloom_seen;
            bloom_seen <= 0;
        end
        else if (bloom_pixel_used) bloom_seen <= 1;
    end
    cdc_mailbox # (.REQUEST_BITS (1),.REPLY_BITS (4)) bloom_status_mailbox (
    .reset_n (global_reset_n),.source_clk (pixel_clk),.destination_clk (DDR3_CLK),
    .send (frame_start && ! bloom_status_busy),.request (1'b0),.busy (bloom_status_busy),.completed (),
    .reply (bloom_status_reply),
    .destination_valid (),.destination_ready (1'b1),.destination_request (),.destination_done (1'b1),
    .destination_reply (bloom_status_mem));
    wire composed_bloom_ready, composed_bloom_deadline;
    wire [3: 0] bloom_ui_status = ! menu_reply [26] ? 4'd0: command_stream_active ? (POST_COMPOSE_BLOOM ? (composed_bloom_deadline ? 4'd7: composed_bloom_ready ? 4'd2: 4'd1): 4'd9):
    ((bloom_status_reply == 2 || bloom_status_reply == 11 || bloom_status_reply == 12 || bloom_status_reply == 13 || bloom_status_reply == 14 || bloom_status_reply == 15) && ! bloom_seen_frame) ? 4'd8: (bloom_status_reply == 0 ? 4'd1: bloom_status_reply);
    wire integer_fallback;
    video_menu_screen # (.BLOOM_ADJUST (BLOOM_ADJUST),.BLOOM_CONTROL (BLOOM_BUILD),.ISEVISION_FB_OBSERVER (ISEVISION_FB_OBSERVER),
    .MULTI_OUTPUT (MULTI_OUTPUT)) menu_screen (.bloom_strength (menu_reply [30: 29]),.bloom_threshold (menu_reply [32: 31]),
    .bloom_status (bloom_ui_status),.show_commands (menu_reply [28]),.logo_enabled (menu_reply [26]),
    .countdown_bcd (menu_reply [25: 18]),.output_720,.integer_fallback,.settings_status (menu_reply [16: 13]),
    .clk (pixel_clk),.reset_n (pixel_reset_n),.frame_start,
    .opened (menu_reply [8]),.submenu ({ menu_reply [17], menu_reply [7: 6] }),.selected (menu_reply [5: 3]),
    .integer_mode (menu_reply [2]),.pixel_width (menu_reply [1: 0]),.diagnostics (menu_reply [12]),.refresh_counter (menu_reply [11]),
    .counter_corner (menu_reply [10: 9]),.x,.y,.raw_de,.rgb (menu_rgb),.mask (menu_mask));
    wire [23: 0] scanned_rgb;
    wire scanned_de, scanned_hs, scanned_vs;
    wire [31: 0] underruns;
    generate if (! (WEAVE_ENABLE && HORIZONTAL_FILTER && ! INTEGER_SCALE_TEST)) begin: no_command_mask
            // Inactive historical configuration removed; release scope retained.
        end
    endgenerate
    // Completed field buffers feed a common scaler. Interlace weaving selects
    // the correct parity before interpolation and framebuffer composition.
    generate if (WEAVE_ENABLE) begin: woven_output
            if (INTEGER_SCALE_TEST) begin: integer_test
                // Inactive historical configuration removed; release scope retained.
            end else if (HORIZONTAL_FILTER) begin: filtered
                video_scanout_filtered # (.ISEVISION_FB_WIDTH (ISEVISION_FB_SDK_ROWS ? 1280: 1472),.ISEVISION_FB_HEIGHT (ISEVISION_FB_SDK_ROWS ? ISEVISION_FB_SDK_ROWS: 236),
                .NATIVE_BLOOM_TEST (BLOOM_DIAGNOSTIC == 3 ? 1: (BLOOM_DIAGNOSTIC == 4 || BLOOM_DIAGNOSTIC == 5) ? 2: 0),
                .BLOOM (BLOOM_BUILD),.BLOOM_LIGHT (1),.SELECTABLE (! DIAGNOSTIC),.MULTI_OUTPUT (MULTI_OUTPUT),.ROW_BITS (DISPLAY_ROW_BITS)) scanout (.bloom_native_reply,
                .bloom_pixel_used,.bloom_reply,.bloom_current,.bloom_next,.bloom_inhibit (command_stream_active),
                .source_x (shared_x),.source_y (shared_y),.isevision_fb_origin_x (shared_origin_x),.isevision_fb_origin_y (shared_origin_y),
                .source_visible (shared_visible),.isevision_fb_geometry_valid (shared_geometry_valid),.native_left_transparent (shared_left_transparent),
                .native_right_transparent (shared_right_transparent),.native_left (shared_left),.native_right (shared_right),
                .native_weight (shared_weight),.native_valid (shared_native_valid),.command_pixels (hide_native_commands),
                .ecs_capture (ecs_choice_sync [2]),.hide_commands (ISEVISION_FB_MENU_FLOW != 0 && command_stream_active && ! menu_reply [28]),.output_720 (scaler_720),
                .integer_fallback,
                .integer_mode (menu_reply [2]),.pixel_width (menu_reply [1: 0]),.clk (pixel_clk),.reset_n (pixel_reset_n),
                .enable (ready_pix [2]),
                .mode_flags (pixel_profile),.x,.y,.raw_de,.raw_hs,.raw_vs,.send,.request,.busy,.completed,.reply,
                .buffer_address,.buffer_data,.buffer_next_data,.rgb (scanned_rgb),.de (scanned_de),.hs (scanned_hs),
                .vs (scanned_vs),.underruns);
            end else begin
// Unreachable alternative removed from the fixed release configuration.
end
        end else begin
// Unreachable alternative removed from the fixed release configuration.
end
    endgenerate
    reg [23: 0] bars_1, bars_2, bars_3, bars_4;

    always @ (posedge pixel_clk) begin
        if (x < (output_720 ? 160: 240)) bars_1 <= 24'hffffff;
        else if (x < (output_720 ? 320: 480)) bars_1 <= 24'hffff00;
        else if (x < (output_720 ? 480: 720)) bars_1 <= 24'h00ffff;
        else if (x < (output_720 ? 640: 960)) bars_1 <= 24'h00ff00;
        else if (x < (output_720 ? 800: 1200)) bars_1 <= 24'hff00ff;
        else if (x < (output_720 ? 960: 1440)) bars_1 <= 24'hff0000;
        else if (x < (output_720 ? 1120: 1680)) bars_1 <= 24'h0000ff;
        else bars_1 <= 0;
        bars_2 <= bars_1;
        bars_3 <= bars_2;
        bars_4 <= bars_3;
    end
    wire [11: 0] diag_x = x + (output_720 ? 12'd640: 12'd0), diag_y = y + (output_720 ? 12'd368: 12'd0);
    wire [23: 0] diag_rgb;
    wire diag_de, diag_hs, diag_vs, diag_mask;
    generate if (DIAGNOSTIC || (WEAVE_ENABLE && HORIZONTAL_FILTER && ! INTEGER_SCALE_TEST)) begin: diagnostic_display
            wire [383: 0] mem_status;
            video_diag_monitor monitor (.clear (diag_clear_mem),.clk (DDR3_CLK),.reset_n,.accepted (packet_valid && packet_ready),
            .packet (mem_packet),.published (published_mem),.memory_fault,.status (mem_status));
            reg [31: 0] sync_count;

            always @ (posedge FPGA_CLK1_50 or negedge ref_reset_n)
            if (! ref_reset_n) sync_count <= 0;
            else if (diag_clear_ref) sync_count <= 0;
            else if (observation_valid) sync_count <= sync_count + 1'b1;
            wire [31: 0] ref_status = { 21'd0, program_fault, rate_fault, boot_memory_ready, hdmi_ready, clock_ready, signal_lost, mode_locked, mode_flags };
            wire [159: 0] ref_data = { sync_count, late_starts, field_ticks, line_ticks, ref_status };
            wire [31: 0] input_vs_edges, capture_clock_hz, aga_clock_hz, legacy_clock_hz, legacy_vs_edges;
            video_capture_clock_monitor clock_monitor (.ref_clk (FPGA_CLK1_50),.ref_reset_n,.cap_clk (c280),
            .cap_reset_n,
            .vsync_n (amiga_vs),.clear (diag_clear_ref),.vs_edges (input_vs_edges),.clock_hz (aga_clock_hz));
            video_capture_clock_monitor legacy_clock_monitor (.ref_clk (FPGA_CLK1_50),.ref_reset_n,.cap_clk (DDR3_CLK),
            .cap_reset_n (reset_n),
            .vsync_n (amiga_vs_raw),.clear (diag_clear_ref),.vs_edges (legacy_vs_edges),.clock_hz (legacy_clock_hz));
            assign capture_clock_hz = aga_ref ? aga_clock_hz: legacy_clock_hz;
            wire ref_busy, mem_busy, cap_busy;
            wire [223: 0] ref_reply;
            wire [383: 0] mem_reply;
            wire [351: 0] cap_reply;
            cdc_mailbox # (.REQUEST_BITS (1),.REPLY_BITS (224)) ref_mailbox (
            .reset_n (global_reset_n),.source_clk (pixel_clk),.destination_clk (FPGA_CLK1_50),
            .send (frame_start && ! ref_busy),.request (1'b0),.busy (ref_busy),.completed (),.reply (ref_reply),
            .destination_valid (),.destination_ready (1'b1),.destination_request (),.destination_done (1'b1),
            .destination_reply ({ capture_clock_hz, input_vs_edges, ref_data }));
            cdc_mailbox # (.REQUEST_BITS (1),.REPLY_BITS (384)) mem_mailbox (
            .reset_n (global_reset_n),.source_clk (pixel_clk),.destination_clk (DDR3_CLK),
            .send (frame_start && ! mem_busy),.request (1'b0),.busy (mem_busy),.completed (),.reply (mem_reply),
            .destination_valid (),.destination_ready (1'b1),.destination_request (),.destination_done (1'b1),
            .destination_reply (mem_status));
            wire aga_diag_busy;
            wire [351: 0] aga_diag_snapshot;
            cdc_mailbox # (.REQUEST_BITS (1),.REPLY_BITS (352)) aga_diag_mailbox (
            .reset_n (global_reset_n),.source_clk (DDR3_CLK),.destination_clk (c280),
            .send (aga_mem [2] && ! aga_diag_busy),.request (1'b0),.busy (aga_diag_busy),.completed (),.reply (aga_diag_snapshot),
            .destination_valid (),.destination_ready (1'b1),.destination_request (),.destination_done (1'b1),
            .destination_reply ({ capture_diag [319: 128], recovery_successes, recovery_episodes, capture_diag [63: 0], rejected_fields }));
            cdc_mailbox # (.REQUEST_BITS (1),.REPLY_BITS (352)) cap_mailbox (
            .reset_n (global_reset_n),.source_clk (pixel_clk),.destination_clk (DDR3_CLK),
            .send (frame_start && ! cap_busy),.request (1'b0),.busy (cap_busy),.completed (),.reply (cap_reply),
            .destination_valid (),.destination_ready (1'b1),.destination_request (),.destination_done (1'b1),
            .destination_reply (aga_mem [2] ? aga_diag_snapshot: legacy_diag));
            video_diag_screen # (.ORIGIN_X (1376),.ORIGIN_Y (544),.SCALE_BITS (1),.MULTI_OUTPUT (MULTI_OUTPUT)) screen (.output_720,
            .raw_x (x),.raw_y (y),.clk (pixel_clk),.reset_n (pixel_reset_n),.frame_start,
            .values ({ cap_reply [351: 32], ref_reply [223: 160], cap_reply [31: 0], mem_reply, ref_reply [159: 0] }),
            .x (diag_x),.y (diag_y),.raw_de,.raw_hs,.raw_vs,
            .rgb (diag_rgb),.overlay_mask (diag_mask),.de (diag_de),.hs (diag_hs),.vs (diag_vs));
        end else begin: no_diagnostics
            // Inactive historical configuration removed; release scope retained.
        end
    endgenerate
    wire [23: 0] isevision_fb_rgb;
    wire isevision_fb_mask;
    reg show_isevision_fb;

    always @ (posedge pixel_clk or negedge pixel_reset_n)
    if (! pixel_reset_n) show_isevision_fb <= 0;
    else if (frame_start) show_isevision_fb <= menu_reply [27];
    generate if (ISEVISION_FB_OBSERVER) begin: isevision_fb_debug_display
            wire isevision_fb_busy, ecs_isevision_fb_busy;
            wire [959: 0] aga_isevision_fb_reply, ecs_isevision_fb_reply;
            wire [959: 0] isevision_fb_reply = ecs_choice_sync [2] ? ecs_isevision_fb_reply: aga_isevision_fb_reply;
            cdc_mailbox # (.REQUEST_BITS (1),.REPLY_BITS (960)) ecs_isevision_fb_mailbox (
            .reset_n (global_reset_n),.source_clk (pixel_clk),.destination_clk (DDR3_CLK),
            .send (frame_start && ! ecs_isevision_fb_busy),.request (1'b0),.busy (ecs_isevision_fb_busy),.completed (),
            .reply (ecs_isevision_fb_reply),
            .destination_valid (),.destination_ready (1'b1),.destination_request (),.destination_done (1'b1),
            .destination_reply (ecs_title_status));
            cdc_mailbox # (.REQUEST_BITS (1),.REPLY_BITS (960)) isevision_fb_mailbox (
            .reset_n (global_reset_n),.source_clk (pixel_clk),.destination_clk ((ISEVISION_FB_DDR_TEST && ISEVISION_FB_GAME_CHECK != 3) ? DDR3_CLK: c280),
            .send (frame_start && ! isevision_fb_busy),.request (1'b0),.busy (isevision_fb_busy),.completed (),
            .reply (aga_isevision_fb_reply),
            .destination_valid (),.destination_ready (1'b1),.destination_request (),.destination_done (1'b1),
            .destination_reply ((ISEVISION_FB_DDR_TEST && ISEVISION_FB_GAME_CHECK != 3) ? isevision_fb_ddr_status: isevision_fb_status));
            isevision_fb_diag_screen # (.PROTOCOL (1),.MENU_FLOW (ISEVISION_FB_MENU_FLOW),.LIVE_DISPLAY (ISEVISION_FB_LIVE_DISPLAY),
            .ARENA_PANORAMA (ISEVISION_FB_ARENA_PANORAMA),.DEBUG_RGB_KEY (ISEVISION_FB_DEBUG_RGB_KEY),.ARENA_CHECK (ISEVISION_FB_ARENA_CHECK),
            .VIEWPORT_ALIGN (ISEVISION_FB_VIEWPORT_ALIGN),.NATIVE_ALIGNMENT (ISEVISION_FB_NATIVE_ALIGNMENT),
            .GAME_CHECK (ISEVISION_FB_GAME_CHECK),.RAW_TRACE (ISEVISION_FB_RAW_TRACE),.DISPLAY_TEST (ISEVISION_FB_DISPLAY_TEST),
            .DDR_TEST (ISEVISION_FB_DDR_TEST),.FREE_IMAGE (ISEVISION_FB_FREE_IMAGE),.EVENT_TRACE (ISEVISION_FB_EVENT_TRACE),
            .UPLOAD_CHECK (ISEVISION_FB_UPLOAD_CHECK),.IMAGE_TRACE (ISEVISION_FB_IMAGE_TRACE),.ORIGIN_X (1376),
            .ORIGIN_Y (544),.SCALE_BITS (1),.MULTI_OUTPUT (MULTI_OUTPUT)) screen (
            .output_720,.raw_x (x),.raw_y (y),.clk (pixel_clk),.reset_n (pixel_reset_n),.frame_start,
            .values ((ISEVISION_FB_MENU_FLOW && isevision_fb_reply [928 +: 32] == 32'h52435632) ? { isevision_fb_reply [959: 928], presentation_diagnostics, isevision_fb_reply [895: 0] }: (ISEVISION_FB_DISPLAY_TEST && ISEVISION_FB_GAME_CHECK != 3) ? { isevision_fb_reply [959: 544], display_underruns, isevision_fb_reply [511: 0] }: isevision_fb_reply),
            .x (diag_x),.y (diag_y),.raw_de,.raw_hs,.raw_vs,
            .rgb (isevision_fb_rgb),.overlay_mask (isevision_fb_mask),.de (),.hs (),.vs ());
        end else begin
// Unreachable alternative removed from the fixed release configuration.
end
    endgenerate
    // Detailed telemetry and refresh overlay share the normal adaptive video timing.
    reg show_diagnostics;

    always @ (posedge pixel_clk or negedge pixel_reset_n)
    if (! pixel_reset_n) show_diagnostics <= 0;
    else if (frame_start) show_diagnostics <= menu_reply [12];
    reg output_frame_toggle;

    always @ (posedge pixel_clk or negedge global_reset_n)
    if (! global_reset_n) output_frame_toggle <= 0;
    else if (frame_start) output_frame_toggle <= ~ output_frame_toggle;
    wire output_observation, output_period_valid;
    wire [31: 0] output_ticks;
    video_output_meter output_meter (.clk (FPGA_CLK1_50),.reset_n (ref_reset_n),
    .frame_toggle (output_frame_toggle),.observation (output_observation),.ticks (output_ticks),.valid (output_period_valid));
    wire input_rate_valid, output_rate_valid;
    wire [19: 0] input_rate_bcd, output_rate_bcd;
    video_refresh_rate input_rate (.clk (FPGA_CLK1_50),.reset_n (ref_reset_n),
    .enable (mode_locked && ! signal_lost && ! mode_changed),.observation (observation_valid),.ticks (field_ticks),
    .valid (input_rate_valid),.bcd (input_rate_bcd));
    video_refresh_rate output_rate (.clk (FPGA_CLK1_50),.reset_n (ref_reset_n),
    .enable (output_period_valid && clock_ready),.observation (output_observation),.ticks (output_ticks),
    .valid (output_rate_valid),.bcd (output_rate_bcd));
    wire refresh_busy;
    wire [42: 0] refresh_reply;
    cdc_mailbox # (.REQUEST_BITS (1),.REPLY_BITS (43)) refresh_mailbox (
    .reset_n (global_reset_n),.source_clk (pixel_clk),.destination_clk (FPGA_CLK1_50),
    .send (frame_start && ! refresh_busy),.request (1'b0),.busy (refresh_busy),.completed (),.reply (refresh_reply),
    .destination_valid (),.destination_ready (1'b1),.destination_request (),.destination_done (1'b1),
    .destination_reply ({ interlaced, input_rate_valid, output_rate_valid, input_rate_bcd, output_rate_bcd }));
    wire [23: 0] refresh_rgb;
    wire refresh_mask;
    video_refresh_screen # (.MULTI_OUTPUT (MULTI_OUTPUT)) refresh_screen (.output_720 (refresh_720),
    .clk (pixel_clk),.reset_n (pixel_reset_n),.frame_start,
    .enabled (menu_reply [11]),.corner (menu_reply [10: 9]),
    .input_bcd (refresh_reply [39: 20]),.output_bcd (refresh_reply [19: 0]),
    .input_valid (refresh_reply [41]),.output_valid (refresh_reply [40]),.interlaced (refresh_reply [42]),
    .x,.y,.raw_de,.rgb (refresh_rgb),.mask (refresh_mask));
    wire [23: 0] splash_rgb;
    wire splash_mask;
    wire [23: 0] menu_logo_rgb;
    wire menu_logo_mask;
    generate if (MULTI_OUTPUT) begin: startup_splash
            video_menu_logo menu_logo (.clk (pixel_clk),.reset_n (pixel_reset_n),.frame_start,
            .opened (menu_reply [8]),.raw_de,.x,.y,.rgb (menu_logo_rgb),.mask (menu_logo_mask));
            if (STARTUP_SPLASH_ENABLE) begin: large_startup_logo
                // Inactive historical configuration removed; release scope retained.
            end else begin: no_large_startup_logo
                assign splash_rgb = 24'd0;
                assign splash_mask = 1'b0;
            end
        end else begin: no_splash
            assign splash_rgb = 0;
            assign splash_mask = 0;
            assign menu_logo_rgb = 0;
            assign menu_logo_mask = 0;
        end
    endgenerate
    wire [23: 0] isevision_fb_frame_rgb;
    wire isevision_fb_frame_mask;
    wire live_overlay_enabled, live_bottom_blank;
    wire command_stream_active, ecs_command_active;
    generate if (ISEVISION_FB_MENU_FLOW != 0) begin: ecs_command_visibility
            isevision_fb_game_presentation activity (.capture_reset_n (ecs_reset_n),.pixel_reset_n,
            .capture_clk (DDR3_CLK),.renew (ecs_control_valid),.pixel_clk,.frame_start,
            .output_720,.raw_de (1'b0),.y (12'd0),.active (ecs_command_active),.bottom_blank (),.diagnostic_status ());
        end else begin
// Unreachable alternative removed from the fixed release configuration.
end
    endgenerate
    // Commands precede image publication during uploads. Track validated control
    // traffic independently so hiding the transport strip also works while loading.
    // This activity gate affects only native command-row presentation, never DDR
    // publication, image validity, decoder input, or the gameplay clipping lease.
    generate if (ISEVISION_FB_MENU_FLOW != 0) begin: command_visibility
            wire aga_active;
            assign command_stream_active = aga_active || ecs_command_active;
            isevision_fb_game_presentation activity (.capture_reset_n (cap_reset_n),.pixel_reset_n,
            .capture_clk (c280),.renew (title_control_valid),.pixel_clk,.frame_start,
            .output_720,.raw_de (1'b0),.y (12'd0),.active (aga_active),
            .bottom_blank (),.diagnostic_status ());
        end else begin
// Unreachable alternative removed from the fixed release configuration.
end
    endgenerate
    wire [31: 0] presentation_diagnostics;
    // Live game pixels and clipping are independent of diagnostic text visibility.
    // Standalone display experiments retain their manual debug-display selection.
    wire isevision_fb_picture_enabled = (ISEVISION_FB_MENU_FLOW != 0) || show_isevision_fb;
    generate if (ISEVISION_FB_SDK_ROWS) begin: sdk_presentation
            // Inactive historical configuration removed; release scope retained.
        end else if (ISEVISION_FB_LIVE_PRESENTATION && ISEVISION_FB_LIVE_DISPLAY && ISEVISION_FB_ARENA_CHECK && ISEVISION_FB_GAME_STREAM_TEST == 2) begin: live_presentation
            // Inactive historical configuration removed; release scope retained.
        end else begin: no_live_presentation
            assign live_overlay_enabled = 1'b1;
            assign live_bottom_blank = 1'b0;
            assign presentation_diagnostics = 0;
        end
    endgenerate
    generate if (ISEVISION_FB_DISPLAY_TEST) begin: isevision_fb_ddr_frame
            // Game flow presents validated DDR content automatically. Other display
            // experiments remain selected by the frame-latched debug switch.
            wire selected_pixel, keyed_margin_blank;
            if (ISEVISION_FB_DEFER_AMIGA_SELECTION && ISEVISION_FB_MENU_FLOW == 0) begin: amiga_pixel_selection
                // Inactive historical configuration removed; release scope retained.
            end else begin
                assign selected_pixel = ddr_display_mask;
                assign keyed_margin_blank = 1'b0;
            end
            assign isevision_fb_frame_rgb = keyed_margin_blank ? 24'd0: ddr_display_rgb;
            assign isevision_fb_frame_mask = (selected_pixel || keyed_margin_blank) && isevision_fb_picture_enabled && live_overlay_enabled;
        end else begin
// Unreachable alternative removed from the fixed release configuration.
end
    endgenerate
    (* preserve *) reg [23: 0] hdmi_rgb_stage;
    (* preserve *) reg hdmi_de_stage, hdmi_hs_stage, hdmi_vs_stage;
    // Delay only the forwarded clock, keeping its sampling edge inside the data
    // eye. TimeQuest includes this physical path in the existing generated-clock
    // setup/hold checks; neither clock frequency nor I/O requirements are relaxed.
    generate if (WEAVE_ENABLE && HORIZONTAL_FILTER && ! INTEGER_SCALE_TEST && ! DIAGNOSTIC) begin: menu_hdmi_clock
            (* keep *) wire forwarded_clock;
            lcell delay (.in (pixel_clk),.out (forwarded_clock));
            assign HDMI_TX_CLK = ~ forwarded_clock;
        end else begin: legacy_hdmi_clock
            // Inactive historical configuration removed; release scope retained.
        end
    endgenerate
    // The shared game scaler has five stages. Other scanout/UI clients have
    // four, so delay their combined fallback and priority by one clock. The
    // Isevision framebuffer result then enters the same final mux without shifting HUD or sync.
    wire [23: 0] aligned_splash_rgb;
    wire aligned_splash_mask;
    generate if (! (POST_COMPOSE_BLOOM && ISEVISION_FB_MENU_FLOW != 0 && BLOOM_BUILD && WEAVE_ENABLE && HORIZONTAL_FILTER && ! INTEGER_SCALE_TEST && ! DIAGNOSTIC)) begin: no_composed_bloom
            // Inactive historical configuration removed; release scope retained.
        end
    endgenerate
    // Align native pixels, framebuffer pixels and overlay controls before the
    // final HDMI stages. Every mask must follow the same latency as its RGB.
    generate if (ISEVISION_FB_MENU_FLOW != 0) begin: shared_output_alignment
            if (BLOOM_BUILD && WEAVE_ENABLE && HORIZONTAL_FILTER && ! INTEGER_SCALE_TEST && ! DIAGNOSTIC) begin: light_display_alignment
                // Native bloom scanout has five stages; pipelined Isevision framebuffer composition has six.
                // Align native pixels, four-stage UI and sync before post-composition bloom.
                reg [23: 0] ui_rgb_q, bars_rgb_q, splash_q;
                reg ui_priority_q, bars_q, lock_q, splash_mask_q;
                reg [23: 0] ui_rgb_qq, bars_rgb_qq, splash_qq, native_rgb_q;
                reg ui_priority_qq, bars_qq, lock_qq, splash_mask_qq, native_de_q, native_hs_q, native_vs_q, hide_q;
                wire [23: 0] selected_ui = POST_COMPOSE_BLOOM ? ui_rgb_qq: ui_rgb_q;
                wire selected_ui_mask = POST_COMPOSE_BLOOM ? ui_priority_qq: ui_priority_q;
                wire [23: 0] selected_native = POST_COMPOSE_BLOOM ? native_rgb_q: scanned_rgb;
                wire selected_de = POST_COMPOSE_BLOOM ? native_de_q: scanned_de;
                wire selected_hs = POST_COMPOSE_BLOOM ? native_hs_q: scanned_hs;
                wire selected_vs = POST_COMPOSE_BLOOM ? native_vs_q: scanned_vs;
                wire selected_bars = POST_COMPOSE_BLOOM ? bars_qq: bars_q;
                wire [23: 0] selected_bars_rgb = POST_COMPOSE_BLOOM ? bars_rgb_qq: bars_rgb_q;
                wire selected_lock = POST_COMPOSE_BLOOM ? lock_qq: lock_q;
                wire selected_hide = POST_COMPOSE_BLOOM ? hide_q: hide_native_commands;
                wire menu_priority = menu_mask;
                wire isevision_fb_priority = show_isevision_fb && isevision_fb_mask;
                wire refresh_priority = refresh_mask;
                wire diag_priority = show_diagnostics && diag_mask;

                always @ (posedge pixel_clk) begin
                    ui_rgb_q <= menu_logo_mask ? menu_logo_rgb: menu_priority ? menu_rgb: isevision_fb_priority ? isevision_fb_rgb: refresh_priority ? refresh_rgb: diag_rgb;
                    ui_priority_q <= menu_logo_mask || menu_priority || isevision_fb_priority || refresh_priority || diag_priority;
                    bars_q <= bars_pix [2];
                    bars_rgb_q <= bars_4;
                    lock_q <= lock_pix [2];
                    splash_q <= splash_rgb;
                    splash_mask_q <= splash_mask;
                    ui_rgb_qq <= ui_rgb_q;
                    ui_priority_qq <= ui_priority_q;
                    bars_rgb_qq <= bars_rgb_q;
                    bars_qq <= bars_q;
                    lock_qq <= lock_q;
                    splash_qq <= splash_q;
                    splash_mask_qq <= splash_mask_q;
                    native_rgb_q <= scanned_rgb;
                    native_de_q <= scanned_de;
                    native_hs_q <= scanned_hs;
                    native_vs_q <= scanned_vs;
                    hide_q <= hide_native_commands;
                end
                wire [23: 0] composed_scene = selected_de ? (selected_bars ? selected_bars_rgb:
                isevision_fb_frame_mask ? isevision_fb_frame_rgb: (selected_lock && ! selected_hide ? selected_native: 24'd0)): 24'd0;
                if (POST_COMPOSE_BLOOM) begin: post_bloom
                    reg [5: 0] start_pipe;
                    wire [23: 0] processed;
                    wire processed_de, processed_hs, processed_vs;
                    reg [23: 0] splash_delay [0: 29];
                    reg [29: 0] splash_valid;

                    always @ (posedge pixel_clk or negedge pixel_reset_n)
                    if (! pixel_reset_n) begin
                        start_pipe <= 0;
                        splash_valid <= 0;
                    end
                    else begin
                        start_pipe <= { start_pipe [4: 0], frame_start };
                        splash_valid <= { splash_valid [28: 0], splash_mask_qq };
                    end

                    always @ (posedge pixel_clk) begin
                        splash_delay [0] <= splash_qq;
                        for (integer j = 1; j < 30; j = j + 1) splash_delay [j] <= splash_delay [j - 1];
                        hdmi_rgb_stage <= processed;
                        hdmi_de_stage <= processed_de;
                        hdmi_hs_stage <= processed_hs;
                        hdmi_vs_stage <= processed_vs;
                    end
                    isevision_fb_composed_bloom bloom (.clk (pixel_clk),.reset_n (pixel_reset_n),.frame_start (start_pipe [5]),
                    .output_720,
                    .enable (command_stream_active && menu_reply [26]),.strength (menu_reply [30: 29]),.threshold (menu_reply [32: 31]),
                    .scene_rgb (composed_scene),.ui_rgb (selected_ui),.ui_mask (selected_ui_mask),
                    .de (selected_de),.hs (selected_hs),.vs (selected_vs),.rgb (processed),
                    .out_de (processed_de),.out_hs (processed_hs),.out_vs (processed_vs),
                    .ready (composed_bloom_ready),.deadline_fault (composed_bloom_deadline));
                    assign aligned_splash_rgb = splash_delay [29];
                    assign aligned_splash_mask = splash_valid [29];
                end else begin
// Unreachable alternative removed from the fixed release configuration.
end
            end else begin: four_stage_display_alignment
                // Inactive historical configuration removed; release scope retained.
            end
        end else begin
// Unreachable alternative removed from the fixed release configuration.
end
    endgenerate
    // Experimental observer build adds one aligned output pipeline stage so the
    // final I/O registers have no splash mux in their input path.
    generate if (ISEVISION_FB_OBSERVER) begin: isevision_fb_hdmi_pipeline
            (* preserve *) reg [23: 0] final_rgb;
            (* preserve *) reg final_de, final_hs, final_vs;

            always @ (posedge pixel_clk) begin
                final_rgb <= aligned_splash_mask ? aligned_splash_rgb: hdmi_rgb_stage;
                final_de <= hdmi_de_stage;
                final_hs <= hdmi_hs_stage;
                final_vs <= hdmi_vs_stage;
                HDMI_TX_D <= final_rgb;
                HDMI_TX_DE <= final_de;
                HDMI_TX_HS <= final_hs;
                HDMI_TX_VS <= final_vs;
            end
        end else begin
// Unreachable alternative removed from the fixed release configuration.
end
    endgenerate
    assign HDMI_I2S = 0;
    assign HDMI_LRCLK = 0;
    assign HDMI_MCLK = 0;
    assign HDMI_SCLK = 0;
    reg [26: 0] heartbeat;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *) reg [2: 0] mode_mem, hdmi_mem, video_fault_mem;

    always @ (posedge DDR3_CLK or negedge reset_n) begin
        if (! reset_n) begin
            heartbeat <= 0;
            mode_mem <= 0;
            hdmi_mem <= 0;
            video_fault_mem <= 0;
        end
        else begin
            heartbeat <= heartbeat + 1'b1;
            mode_mem <= { mode_mem [1: 0], mode_locked };
            hdmi_mem <= { hdmi_mem [1: 0], hdmi_ready };
            video_fault_mem <= { video_fault_mem [1: 0], (| underruns) || (| rejected_fields) || hdmi_error || program_fault || rate_fault };
        end
    end
    assign LED = { heartbeat [26], video_fault_mem [2], memory_fault, frame_valid, mode_mem [2],
    arm_mem [2], hdmi_mem [2], reset_n };
    soc_system u0 (
    .hps_reset_n (hps_reset_n),
    .memory_pll_locked (pll_locked),
    //Clock&Reset
    .clk_clk (FPGA_CLK1_50), //                            clk.clk
    .ddr3_clk_clk (DDR3_CLK), //                    clk_ddr3.clk

    //HPS ddr3
    .memory_mem_a (HPS_DDR3_ADDR), //                memory.mem_a
    .memory_mem_ba (HPS_DDR3_BA), //                .mem_ba
    .memory_mem_ck (HPS_DDR3_CK_P), //                .mem_ck
    .memory_mem_ck_n (HPS_DDR3_CK_N), //                .mem_ck_n
    .memory_mem_cke (HPS_DDR3_CKE), //                .mem_cke
    .memory_mem_cs_n (HPS_DDR3_CS_N), //                .mem_cs_n
    .memory_mem_ras_n (HPS_DDR3_RAS_N), //                .mem_ras_n
    .memory_mem_cas_n (HPS_DDR3_CAS_N), //                .mem_cas_n
    .memory_mem_we_n (HPS_DDR3_WE_N), //                .mem_we_n
    .memory_mem_reset_n (HPS_DDR3_RESET_N), //                .mem_reset_n
    .memory_mem_dq (HPS_DDR3_DQ), //                .mem_dq
    .memory_mem_dqs (HPS_DDR3_DQS_P), //                .mem_dqs
    .memory_mem_dqs_n (HPS_DDR3_DQS_N), //                .mem_dqs_n
    .memory_mem_odt (HPS_DDR3_ODT), //                .mem_odt
    .memory_mem_dm (HPS_DDR3_DM), //                .mem_dm
    .memory_oct_rzqin (HPS_DDR3_RZQ), //                .oct_rzqin

    .ddr3_hps_f2h_sdram0_clock_clk (DDR3_CLK), // ddr3_0_hps_f2h_sdram0_clock.clk
    .ddr3_hps_f2h_sdram0_data_address (ddr3_avl_addr), //  ddr3_0_hps_f2h_sdram0_data.address
    .ddr3_hps_f2h_sdram0_data_read (ddr3_avl_read_req), //                            .read
    .ddr3_hps_f2h_sdram0_data_readdata (ddr3_avl_rdata), //                            .readdata
    .ddr3_hps_f2h_sdram0_data_write (ddr3_avl_write_req), //                            .write
    .ddr3_hps_f2h_sdram0_data_writedata (ddr3_avl_wdata), //                            .writedata
    .ddr3_hps_f2h_sdram0_data_readdatavalid (ddr3_avl_rdata_valid), //                            .readdatavalid
    .ddr3_hps_f2h_sdram0_data_waitrequest (ddr3_avl_ready), //                            .waitrequest
    .ddr3_hps_f2h_sdram0_data_byteenable (ddr3_byteenable), //                            .byteenable
    .ddr3_hps_f2h_sdram0_data_burstcount (ddr3_avl_size) //                            .burstcount

    );

endmodule
`default_nettype wire

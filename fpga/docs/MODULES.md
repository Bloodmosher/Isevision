# Module index

Copyright (c) 2027 Isevision project. SPDX-License-Identifier: MIT.

Start with the architecture guide, then follow the module links below. Each
source begins with a responsibility and timing/ownership note. A few files
contain several related helper modules.

| Source | Role |
|---|---|
| [a4k_video_top.sv](../core/a4k_video_top.sv) | System integration and clock-domain boundaries |
| [amiga_capture_packets.sv](../core/amiga_capture_packets.sv) | Native capture and packed pixel records |
| [capture_recovery_monitor.sv](../core/capture_recovery_monitor.sv) | Bounded capture recovery and diagnostics |
| [ecs_isevision_fb_live_control.sv](../core/ecs_isevision_fb_live_control.sv) | ECS control-word qualification |
| [ecs_isevision_fb_protocol_framing.sv](../core/ecs_isevision_fb_protocol_framing.sv) | ECS payload window qualification |
| [ecs_isevision_fb_protocol_line_sync.sv](../core/ecs_isevision_fb_protocol_line_sync.sv) | Sample-enabled marker acquisition |
| [ecs_isevision_fb_protocol_source.sv](../core/ecs_isevision_fb_protocol_source.sv) | Sample-enabled ECS protocol decoding |
| [isevision_fb_protocol_pipeline.sv](../core/isevision_fb_protocol_pipeline.sv) | Isevision framebuffer integration |
| [isevision_fb_protocol_scanout.sv](../core/isevision_fb_protocol_scanout.sv) | Framebuffer pixel selection |
| [legacy_capture_packets.sv](../core/legacy_capture_packets.sv) | ECS pixel packing |
| [legacy_field_tags.sv](../core/legacy_field_tags.sv) | Interlace field identity |
| [legacy_frontend.sv](../core/legacy_frontend.sv) | ECS capture frontend |
| [legacy_picture_inputs.sv](../core/legacy_picture_inputs.sv) | ECS input sampling and stable viewport origin |
| [universal_detect.sv](../core/universal_detect.sv) | Automatic video-interface selection |
| [video_diag_screen.sv](../core/video_diag_screen.sv) | General diagnostic renderer |
| [video_rate_match.sv](../core/video_rate_match.sv) | HDMI refresh matching |
| [video_scanout_filtered.sv](../core/video_scanout_filtered.sv) | Shared scaler and transparency sampling |
| [adv7513_setup.sv](../rtl/adv7513_setup.sv) | HDMI transmitter setup |
| [amiga_rgb_map.sv](../rtl/amiga_rgb_map.sv) | Carrier pin mapping |
| [avalon_burst_master.sv](../rtl/avalon_burst_master.sv) | Avalon burst transport |
| [bloom_box.sv](../rtl/bloom_box.sv) | Spatial bloom filtering |
| [bloom_fixed9.sv](../rtl/bloom_fixed9.sv) | Fixed-coefficient bloom arithmetic |
| [bloom_light.sv](../rtl/bloom_light.sv) | Resource-conscious bloom pipeline |
| [bloom_line_buffer_pair.sv](../rtl/bloom_line_buffer_pair.sv) | Bloom neighborhood storage |
| [capture_fifo.sv](../rtl/capture_fifo.sv) | Capture-to-memory queue |
| [cdc_mailbox.sv](../rtl/cdc_mailbox.sv) | Coherent clock-domain mailbox |
| [video_menu_screen.sv](../rtl/display/video_menu_screen.sv) | Menu character renderer |
| [video_refresh_screen.sv](../rtl/display/video_refresh_screen.sv) | Refresh-counter overlay |
| [video_timing.sv](../rtl/display/video_timing.sv) | HDMI raster timing |
| [isevision_fb_ddr_arbiter.sv](../rtl/framebuffer/isevision_fb_ddr_arbiter.sv) | Shared DDR arbitration |
| [hps_memory_port.sv](../rtl/hps_memory_port.sv) | HPS DDR interface adapter |
| [i2c_write24.sv](../rtl/i2c_write24.sv) | I2C register-write engine |
| [isevision_fb_composed_bloom.sv](../rtl/isevision_fb_composed_bloom.sv) | Bloom after composition |
| [isevision_fb_ddr_selftest.sv](../rtl/isevision_fb_ddr_selftest.sv) | Framebuffer memory initialization |
| [isevision_fb_ddr_upload_port.sv](../rtl/isevision_fb_ddr_upload_port.sv) | Upload-to-DDR adapter |
| [isevision_fb_diag_screen.sv](../rtl/isevision_fb_diag_screen.sv) | Framebuffer diagnostic overlay |
| [isevision_fb_game_line_buffer.sv](../rtl/isevision_fb_game_line_buffer.sv) | Framebuffer line storage |
| [isevision_fb_game_presentation.sv](../rtl/isevision_fb_game_presentation.sv) | Display policy selection |
| [isevision_fb_karate_compositor.sv](../rtl/isevision_fb_karate_compositor.sv) | Amiga/framebuffer composition |
| [isevision_fb_karate_raster.sv](../rtl/isevision_fb_karate_raster.sv) | Legacy-compatible framebuffer raster |
| [isevision_fb_karate_registers.sv](../rtl/isevision_fb_karate_registers.sv) | Palette and display registers |
| [isevision_fb_live_control.sv](../rtl/isevision_fb_live_control.sv) | Control-word qualification |
| [isevision_fb_protocol_capture_bridge.sv](../rtl/isevision_fb_protocol_capture_bridge.sv) | Transaction clock-domain crossing |
| [isevision_fb_protocol_display_commit.sv](../rtl/isevision_fb_protocol_display_commit.sv) | Coherent display-state publication |
| [isevision_fb_protocol_event_queue.sv](../rtl/isevision_fb_protocol_event_queue.sv) | Decoupling input raster from memory service |
| [isevision_fb_protocol_framing.sv](../rtl/isevision_fb_protocol_framing.sv) | Payload window qualification |
| [isevision_fb_protocol_line_reader.sv](../rtl/isevision_fb_protocol_line_reader.sv) | Framebuffer row fetch |
| [isevision_fb_protocol_line_sync.sv](../rtl/isevision_fb_protocol_line_sync.sv) | Per-line marker acquisition |
| [isevision_fb_protocol_memory.sv](../rtl/isevision_fb_protocol_memory.sv) | Persistent memory transaction owner |
| [isevision_fb_protocol_native_rows.sv](../rtl/isevision_fb_protocol_native_rows.sv) | Native address interpretation |
| [isevision_fb_protocol_receiver.sv](../rtl/isevision_fb_protocol_receiver.sv) | Payload symbol assembly |
| [isevision_fb_protocol_row_writer.sv](../rtl/isevision_fb_protocol_row_writer.sv) | DDR row writes and fences |
| [isevision_fb_protocol_source.sv](../rtl/isevision_fb_protocol_source.sv) | Raster-to-transaction decoder |
| [isevision_fb_trace_sd.sv](../rtl/isevision_fb_trace_sd.sv) | Diagnostic trace export |
| [isevision_fb_transport_receiver.sv](../rtl/isevision_fb_transport_receiver.sv) | Legacy command transport |
| [reset_release.sv](../rtl/reset_release.sv) | Synchronous reset release |
| [video_boot_control.sv](../rtl/video_boot_control.sv) | Boot-service readiness crossing |
| [video_clock_control.sv](../rtl/video_clock_control.sv) | Safe output clock selection |
| [video_clock_gate.sv](../rtl/video_clock_gate.sv) | Glitch-free clock gate |
| [video_diag_monitor.sv](../rtl/video_diag_monitor.sv) | Diagnostic snapshot collection |
| [video_field_pool.sv](../rtl/video_field_pool.sv) | Captured field ownership |
| [video_field_tags.sv](../rtl/video_field_tags.sv) | Native field parity tagging |
| [video_fractional_pll.v](../rtl/video_fractional_pll.v) | Fractional pixel-clock PLL wrapper |
| [video_integer_geometry.sv](../rtl/video_integer_geometry.sv) | Source-to-output geometry |
| [video_line_buffer.sv](../rtl/video_line_buffer.sv) | Scanout line cache |
| [video_line_buffer_pair.sv](../rtl/video_line_buffer_pair.sv) | Adjacent-line cache |
| [video_memory_rolling.sv](../rtl/video_memory_rolling.sv) | Regression reference for rolling video memory |
| [video_memory_rolling_bloom.sv](../rtl/video_memory_rolling_bloom.sv) | Video memory and bloom scheduling |
| [video_menu_button.sv](../rtl/video_menu_button.sv) | Button conditioning |
| [video_menu_control.sv](../rtl/video_menu_control.sv) | Menu state and settings |
| [video_menu_logo.sv](../rtl/video_menu_logo.sv) | Indexed logo ROM |
| [video_mode_classifier.sv](../rtl/video_mode_classifier.sv) | Raster qualification and mode classification |
| [video_pixel_clocks.sv](../rtl/video_pixel_clocks.sv) | Pixel PLL generation |
| [video_pll_programmer.sv](../rtl/video_pll_programmer.sv) | PLL reconfiguration transaction |
| [video_refresh_rate.sv](../rtl/video_refresh_rate.sv) | Refresh-rate display measurement |
| [video_settings_link.sv](../rtl/video_settings_link.sv) | Persistent settings service handshake |
| [video_sync_meter.sv](../rtl/video_sync_meter.sv) | Reference-clock timing measurement |

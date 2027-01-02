# Architecture and reading guide

Copyright (c) 2027 Isevision project. SPDX-License-Identifier: MIT.

## Follow one pixel

1. **Pins and interface selection.** `rtl/amiga_rgb_map.sv` maps header pins.
   `core/universal_detect.sv` qualifies available clocks and freezes the choice
   of frontend until reset. This is interface detection, not motherboard ID.
2. **Capture.** AGA uses the native capture clock and full RGB input. ECS uses
   `core/legacy_picture_inputs.sv`: both edges of the 100 MHz clock observe
   CDAC/RGB444/PIXELSW, and phase-qualified samples carry a `sample_ce` pulse.
   RGB444 is expanded into the common pixel representation. PIXELSW is sampled
   with RGB; high means transparent for the framebuffer composition policy.
3. **Packets and fields.** Capture modules assemble pixel words and start/end
   metadata. Incomplete widths or failed fields are rejected. Field tags and
   `video_field_pool` keep completed fields separate from the buffer being
   written. Interlace weaves the proper complementary fields.
4. **Memory.** The rolling memory engine schedules capture writes and output
   row reads. The DDR arbiter serializes native video and framebuffer traffic.
   Avalon requests stay stable under backpressure; completion follows accepted
   beats and returned read data, not a fixed number of clock cycles.
5. **Scale and compose.** Shared geometry maps the HDMI raster to source
   coordinates. Line buffers feed integer scaling or horizontal interpolation.
   The framebuffer uses the same coordinates to stay aligned with Amiga pixels.
   Transparency is a separate bit, so black graphics need not disappear.
6. **Effects and overlays.** Bloom, menu, logo, diagnostic text and refresh
   display retain their established pipelines. Each color path needs a mask
   and sync/data-enable path with the same latency.
7. **HDMI.** The output timing generator supplies the HDMI raster. The adaptive
   rate matcher measures source cadence over multiple fields and requests safe
   PLL updates, reducing repeated/skipped frames during scrolling.

## Clock domains

| Domain | Responsibility | Crossing discipline |
|---|---|---|
| 50 MHz reference | Detection, sync measurements, menu and control | Synchronize controls; coherently transfer bundles |
| Native capture (`c280`) | AGA RGB/PIXELSW and raster protocol | Packet FIFO and transaction bridge |
| 100 MHz memory (`DDR3_CLK`) | DDR scheduling and ECS sampling/decoding | Sample enable is **not** a clock |
| Pixel clock | Scaler, composition, effects and HDMI raster | Mailboxed geometry/rows, synchronized frame controls |

`reset_release` asserts reset asynchronously and releases it synchronously in
its own domain. Never replace an entire coherent mailbox with independent bit
synchronizers. A synchronizer only mitigates metastability; it does not make a
multi-bit transaction atomic. Never mux the live AGA and memory clock nets to
select a machine; the selected data path uses its own existing clock.

The ECS sampling grid is 5 ns because both edges of the 100 MHz clock are
observed. Its source viewport starts from a CDAC-pair count, avoiding the drift
that a fixed FPGA-cycle delay would introduce. Only first-stage asynchronous
sampling paths are excepted; aligned sample stages remain timing checked.

## Isevision framebuffer transport

`isevision_fb_live_control` accepts raster-encoded control words. Framing and
line-marker acquisition identify payload windows; the receiver assembles bytes.
The source and event queue present transactions to the capture bridge. The ECS
versions perform the same interpretation with sample-enabled raster state.
Handshakes still run on every memory-clock cycle even when `sample_ce` is low.

The memory owner distinguishes image rows, register updates, controls and source
frame boundaries. A write fence completes the row before it can be consumed.
Palette/register updates invalidate display generations so color animation can
change stored-image appearance without a new image upload. Per-row display
metadata controls the native address progression and composition policy.

The legacy address width, command values, packet layout, palette ordering and
compatibility padding are unchanged. The two omitted tail rows in the qualified
game profile are deliberate padding; normal rows still require valid framing.
Do not generalize this exception into accepting incomplete arbitrary uploads.

The memory initializer is still required. Its historical `selftest` name does
not mean it can be deleted: live traffic waits for its completion. Likewise,
recovery counters and trace export are retained features, not obsolete builds.

## Read the RTL in this order

- `core/a4k_video_top.sv`: domain boundaries and integration. The entity name is
  retained for continuity with established constraints; it handles both families.
- `core/legacy_picture_inputs.sv`, `legacy_frontend.sv` and
  `amiga_capture_packets.sv`: sampling and capture ownership.
- `rtl/cdc_mailbox.sv`, `capture_fifo.sv`, `video_field_pool.sv`: crossings and
  buffer lifetime.
- `rtl/video_memory_rolling_bloom.sv`, `avalon_burst_master.sv`: memory scheduling.
- `core/isevision_fb_protocol_pipeline.sv` and
  `rtl/isevision_fb_protocol_memory.sv`: framebuffer transport and persistence.
- `core/video_scanout_filtered.sv`, `rtl/video_integer_geometry.sv`, and
  `core/isevision_fb_protocol_scanout.sv`: geometry, interpolation and composition.
- `rtl/bloom_light.sv`, `rtl/isevision_fb_composed_bloom.sv`: spatial effects.
- `core/video_rate_match.sv`, `rtl/video_clock_control.sv`: smooth output cadence.

## Timing is part of correctness

Preserve explicit register stages, widths, signedness, RAM inference attributes,
and local copies of high-fanout controls. A source-equivalent rewrite can change
placement enough to fail timing. `core/audit.tcl` checks all four device corners,
including setup, hold, recovery/removal, ECS sample banks and PIXELSW. The fitter
margin file applies extra optimization targets only during fitting; it does not
relax release requirements. Review net-delay and unconstrained-path reports too.

## Recovery and testing

Screen-mode changes and startup can cause rejected fields while timing settles.
The recovery monitor counts episodes separately from individual failures and
restarts capture after qualification. A quiet counter is useful evidence, but
is not a substitute for validating bottom rows, alternating interlace fields,
PIXELSW edges, background enable/disable, palette animation and smooth scrolling.

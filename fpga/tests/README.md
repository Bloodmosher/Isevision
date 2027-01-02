# Regression suite

Copyright (c) 2027 Isevision project. SPDX-License-Identifier: MIT.
Author and contributor: Bloodmosher.

Run `bash tests/run_all.sh` from WSL. Set `IVERILOG_ROOT` when using a different
Icarus installation. The scripts return nonzero on failure; output goes under
`build/core/`. Review all group results and reject fatal/error output before
release. The historical release packagers are archived locally and are no longer
part of this workflow.

Also run `bash tests/test_ecs_alignment.sh`, `bash tests/test_ecs_window.sh`, and
`bash tests/test_command_mask.sh` for the ECS command alignment, trace window,
and presentation-mask regressions. Together with the main suite these cover
34 required result groups.

| Area | What the tests protect |
|---|---|
| Interface detection | Missing/delayed clocks, wrong frequency, PAL/NTSC and frozen choice |
| Refresh/clock control | Fine updates, source loss, stalls, timeout and safe output switching |
| Menu/settings | Defaults, adjustment wrapping, reset, load/save and service handshakes |
| Native PIXELSW | RGB alignment, packing lanes, partial words, interpolation and command hiding |
| ECS frontend | PAL/NTSC capture under stalls and aligned transparency |
| Recovery | Rejected fields, episode/recovery behavior and restart |
| Field cadence | Complete buffer ownership, repeats/skips and interlace pairing |
| PAL memory | All 288 progressive / 576 woven rows, including row 255 and bottom rows |
| Sampling origin | Seven HS skews, PAL/NTSC and recovery on/off: 28 cases |
| Geometry | Scheduled calculations, restart, reset and live mode changes |
| Inactive framebuffer | Native Workbench fallback, enable/disable boundaries, margins and faults |
| Protocol decoding | Captured/synthetic preambles, shifted windows, native addresses and rejected false sync |
| Full ECS/AGA upload | 708 rows and 260,544 bytes per interface, with competing DDR reads |
| Sampled ECS replay | Actual dual-edge CDAC/RGB444 frontend feeding the protocol decoder |
| Auxiliary updates | 343 sender words in CoPro and palette contexts; wrong headers/slots rejected |

The fixtures are bounded protocol captures needed for regression, not a bundled
game. Preserve their bytes when changing source organization. Expected data is
independent of the formatting/renaming transformation. Hardware checks remain
necessary for electrical timing, monitor behavior and subjective scrolling.

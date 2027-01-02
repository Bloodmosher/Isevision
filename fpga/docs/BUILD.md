# Build and validation

Copyright (c) 2027 Isevision project. SPDX-License-Identifier: MIT.

## FPGA image

Use Intel Quartus Prime Lite 24.1std with Cyclone V support. The target device is
5CSEBA6U23I7 on the DE10-Nano. From the project root in PowerShell:

```powershell
powershell -NoProfile -File core/compile.ps1
```

The script runs map, fit, assembler, timing analysis and the explicit multi-corner
audit in order, stopping at a failed stage. It currently uses the installed
Quartus path recorded in that script; adjust the tool path for another machine.
The project is `isevision.qpf`. Results are under `build/core/` and
`build/core/quartus/`. Do not reuse old databases from another source tree.

## Simulations

The retained Icarus regressions run under WSL:

```powershell
wsl.exe bash tests/run_all.sh
```

The scripts currently identify the locally installed Icarus runtime and Intel
simulation library by path. Those tool dependencies are outside the repository;
source and data fixtures are inside it. Set `IVERILOG_ROOT` to another compatible runtime when porting the
test setup. Every suite exits nonzero on failure. Logs are under `build/core/`.
The origin test additionally covers PAL/NTSC, seven HS skews and recovery on/off.

The full suite covers native/ECS capture, interlace and PAL bottom rows, recovery,
refresh control, settings/menu, inactive framebuffer fallback, PIXELSW packing
and interpolation, sampled ECS protocol replay, complete ECS/AGA DDR uploads,
and palette/CoPro auxiliary transactions.

## Boot service

`boot/effects_video.cmd` is the resident U-Boot settings/trace service.
`python scripts/make_effects_boot.py` packages it as a CRC-checked legacy script
image under `build/effects_boot/`. The generated script must accompany the new
FPGA image when installing the release; do not mix boot scripts from old builds.

## Release checks

Check all stage logs, the four-corner timing audit, unconstrained paths, pin
assignments and test logs before distributing an image. A successful Quartus
exit alone does not establish timing closure; check for negative slack and
"Timing requirements not met" as well as the architecture audit result.

The original cleanup-equivalence checker and release-specific packaging scripts
have been moved to the local, ignored `archive/cleanup-migration/` directory.
They are historical tools and are not part of the checked-in build workflow.
There is currently no active automated release-packaging script.

After validation, the FPGA artifact is `build/core/quartus/isevision.rbf`
(installed as `soc_system.rbf`) and the boot helper is
`build/effects_boot/u-boot.scr`. Keep the stage logs, timing audit and test logs
with any release. Existing validated packages under `build/` remain unchanged.

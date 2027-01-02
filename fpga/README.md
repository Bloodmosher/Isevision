# Isevision FPGA core

Copyright (c) 2027 Isevision project. SPDX-License-Identifier: MIT.
Author and contributor: **Bloodmosher**.

This is the standalone universal-core source tree, cleaned from the UNI4 release.
It supports the established AGA and ECS capture paths, automatic interface
selection, PAL/NTSC geometry and weaving, adaptive HDMI refresh, the Isevision
framebuffer, aligned PIXELSW composition, bloom, the normal menu and settings.
This cleanup does not add screen modes or change the legacy framebuffer protocol.

## Start here

- [Architecture and reading guide](docs/ARCHITECTURE.md)
- [Module index](docs/MODULES.md)
- [Build and test instructions](docs/BUILD.md)
- [Validation record](docs/VALIDATION.md)
- [Compatibility and cleanup boundaries](docs/COMPATIBILITY.md)
- [License](LICENSE), [authors](AUTHORS.md), [contributors](CONTRIBUTORS.md)
- [Third-party notices](THIRD_PARTY.md)

`isevision.qpf` / `isevision.qsf` select the one supported release configuration.
`core/` contains the universal frontend and integration modules; `rtl/` contains
shared capture, memory, display, framebuffer and effect modules. `board/` holds
pin assignments and timing constraints. `tests/` contains retained regressions
and their fixtures. `vendor/` is unchanged Intel/Altera IP. `boot/` contains the
resident HPS service source. Generated results belong under `build/`.

The original `hdmi_hps` folder and earlier SD-card releases remain unchanged.

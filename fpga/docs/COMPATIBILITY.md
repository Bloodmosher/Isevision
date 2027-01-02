# Compatibility and cleanup boundaries

Copyright (c) 2027 Isevision project. SPDX-License-Identifier: MIT.

The reference is the completed UNI4 universal build. This tree retains its
runtime functions and supported mode coverage. No change to the electrical pin
mapping, memory map, wire command values or PIXELSW polarity is intended.

Earlier standalone carrier probes, experiment projects, build outputs and
obsolete source alternatives are not copied into this tree. Current simulations
remain: they protect functionality rather than adding a synthesized test system.
The DDR initializer and user-visible diagnostics remain because they still run.

Constant-false bodies and alternatives excluded by the release parameters are
removed. Some empty named generate scopes and historical parameter names remain
to preserve hierarchy-based constraints and the auditable build selection.
This is one supported release configuration, not a promise that the archived
experimental parameter combinations can still be built. Use the untouched
original tree to investigate those configurations.

Source names and comments use `isevision_fb` for the Isevision framebuffer.
The menu wording is renamed within the existing character-ROM dimensions.
The diagnostic SD trace filename is renamed with the boot service; load both
new SD files together. Numeric signatures and wire protocol constants retain
their old values deliberately, because changing them would break compatibility.
Historical source paths in migration evidence identify the baseline and are
not names used by the new core.

The approved menu logo ROM and image data are unchanged. Vendor IP retains its
original licensing and bytes. The root MIT license does not relicense vendor
components or third-party game content present in capture fixtures.

Compilation, token comparison and regression success are evidence of preserved
behavior, not a substitute for hardware qualification of a newly placed image.
The cleanup does not expand ECS custom/high-scan support or add FPGA audio.

The cleanup uses fitter seed 40 instead of UNI4's seed 39 to close timing after
renaming the hierarchy. This affects physical placement only; the timing
requirements and runtime logic are unchanged.

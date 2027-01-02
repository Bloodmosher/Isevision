# Cleanup validation

Copyright (c) 2027 Isevision project. SPDX-License-Identifier: MIT.

- 31 regression groups passed, including the 28-case horizontal-origin matrix.
- 101 retained RTL/test files matched the UNI4 baseline after identifier/path
  renaming and static release selection. Runtime logic tokens match.
- Four explicitly reviewed menu-label substitutions changed 66 character bytes;
  all other menu logic, addresses and glyph bytes match.
- 14 project/timing configuration files matched their effective baseline content
  after naming, explicit removal of unused source-list entries, and the documented
  placement-only fitter seed change from 39 to 40.
- All 130 vendor files and the retained ROM/fixture data match byte-for-byte.
- The synthesized inventory contains the same 171 elaborated entities after
  naming translation. Synthesis completed successfully.
- All project-owned source files have the requested MIT SPDX/copyright header.

The initial seed-39 placement missed setup by 0.110 ns at the slow -40 C corner
(ECS framebuffer ingress RAM write enable). Seed 40 changes placement only;
no clock period, timing exception, pin assignment or runtime RTL was altered.
Seed 40 passed synthesis, fit, assembly and all four timing corners. The worst
setup slack is 0.360 ns; the minimum reported overall slack is 0.076 ns.
ECS sampler margin is 0.199 ns, PIXELSW margin 0.390 ns, and net-delay margin
1.452 ns. Only the expected reserved JTAG ports remain unconstrained.
Carrier/HDMI pins and the 171-module elaborated inventory match the baseline.
The validated SD pair and hashes are in build/release. This image has not yet
been tested on hardware.

The comparison is a lexical/static-selection check, not a general formal
sequential-equivalence proof. It is combined with regression, elaboration, pin
and timing checks. Earlier source and release folders remain unchanged.

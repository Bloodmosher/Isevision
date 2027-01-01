<!-- SPDX-FileCopyrightText: 2027 Isevision project -->
<!-- SPDX-License-Identifier: MIT -->

<p align="center">
  <img src="logos/isevision-aga-ecs-github-wide-spacing-v2.png" alt="Isevision AGA / ECS" width="960">
</p>

<p align="center">
  <strong>Amiga video on HDMI—with flicker fixing, a frame buffer, and real-time effects.</strong>
</p>

<p align="center">
  <a href="fpga/">FPGA source &amp; documentation</a> &nbsp;·&nbsp;
  <a href="boards/">Hardware &amp; KiCad designs</a> &nbsp;·&nbsp;
</p>

Isevision is an FPGA-based video project for classic Amigas, built around the **Terasic DE10-Nano**. It captures digital video from the Amiga, buffers it in DDR memory, and produces an HDMI picture. The universal FPGA core supports AGA and ECS capture paths, with adapter board designs for the A2000/A3000/A4000 video slot and the A500 Denise socket.

- **HDMI output and flicker fixing.** Capture native Amiga video and combine complementary interlaced fields into a progressive picture, keeping fine static detail steady.
- **Smooth scrolling.** Adaptive refresh follows the Amiga's measured video cadence, reducing the repeated or skipped pictures that can cause periodic hitches.
- **A choice of scaling.** Use integer scaling for crisp pixel edges or horizontal interpolation for a smoother appearance.
- **A persistent frame buffer.** Amiga software can encode graphics and commands into the video signal. The FPGA decodes them, stores graphics in memory, and displays them alongside native Amiga video.
- **Aligned composition.** The Amiga's PIXELSW signal controls transparency, allowing stored graphics and native foreground pixels to work together without treating every black pixel as transparent.
- **Real-time bloom.** Add a soft glow around bright areas in the FPGA, without making the Amiga render the effect.
- **On-screen controls.** A button-operated menu provides display settings and diagnostics.

Start in **[fpga/](fpga/)** for the core, architecture, build instructions, and validation notes. Explore **[boards/](boards/)** for the universal video-slot boards and the A500 internal and ribbon-connected external variants, including their KiCad projects and assembly documentation. Supported modes, hardware requirements, and qualification status are documented with each project.

Copyright (c) 2027 **Isevision project**. Isevision-authored sources are MIT-licensed; see the licenses in [fpga/](fpga/LICENSE) and the individual board folders. Third-party components retain their own licenses and notices.

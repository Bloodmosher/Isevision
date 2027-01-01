<!--
SPDX-FileCopyrightText: 2027 Isevision project
SPDX-License-Identifier: MIT
-->

# Manufacturing package — ISEVISION AGA/ECS UNIVERSAL

Current configuration: regulated 3.3 V, SN74CB3T16211DGGR translators, schematic Rev 1.0. This summary supersedes the historical manufacturing notes archived under reference/. See reports/PREORDER_REVIEW.md for the 2026-12-21 pre-order audit and the completed regulator input capacitor addition.

## Upload files

- gerber-isevision_universal.zip: gerber folder contents at ZIP root.
- isevision_universal-BOM.xlsx: six BOM groups, ten components.
- isevision_universal-CPL.xlsx: ten top-side placements.

## Current assembly

U1/U2: SN74CB3T16211DGGR, C2653275, supplied by local +3V3. U3: TLV74333PDBVR, C408972, supplied by slot +5V. C1/C2: 100 nF 0805, C2215541. C3/C4: 1 µF 0805, CL21B105KBFNFNE / C318709. C3 bypasses the +3V3 output; C4 bypasses U3 IN (+5V) to GND. C4 is at (208.0539, 114.5) mm with a 2.43 mm trace to U3 IN.

J1/J2: reference tall 2x20 female sockets, inventory C9900042050. J3: vertical Wurth 61300211121, C2915055, 1.10 mm finished holes. J3.1 is MENU_BUTTON_N; J3.2 is GND.

J1/J2 moved 10 mm left and 2 mm up. KiCad pad-array centers are J1 (155.87, 96.77) mm and J2 (155.87, 33.27) mm, maintaining 63.50 mm spacing. Top-side rotations are J1 270 degrees and J2 90 degrees. CPL coordinates use absolute origin, millimetres, positive X right and positive Y up; exported Y is therefore negative. Confirm supplier placement rotations in the assembly preview.

J1 video pinout matches the prototype. A2000 auxiliary signals use J1 pads 21–25; former J2 auxiliary pins are NC. Menu reaches J2.9 / module GPIO0 physical 10 / AH3. Carrier GND pads 11/29 mate with module physical 12/30; carrier pads 12/30 are NC and mate with module supplies. See HEADER_PINOUT.md.

Both logos moved 5 mm left. Upper-left mounting hole H3 moved 7 mm right. Eleven open-area GND stitches lie between J1/J2 in a 4–3–4 pattern. J1.11 connects through ground fill; the redundant spur and via have been removed.

## Fabrication

Two copper layers, nominal thickness 1.6 mm; board outline extent 175.0568 x 106.57682 mm. Card-edge contacts are on both faces. Confirm gold-finger finish, bevel, and any panelization with the fabricator. These settings and physical socket fit are not fully established by Gerber files alone.

Fresh DRC/ERC pass; independent pin, placement, ZIP and regenerated fabrication checks pass. SHA256SUMS.json identifies the current package. The review is a file/design audit, not hardware qualification. No order has been submitted.

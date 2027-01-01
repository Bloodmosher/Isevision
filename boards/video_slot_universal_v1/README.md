<!--
SPDX-FileCopyrightText: 2027 Isevision project
SPDX-License-Identifier: MIT
-->

# ISEVISION AGA — A2000 / A4000, no parallel port

## C4 regulator input bypass

Added C4 (1 µF 0805, C318709) at U3 IN, between +5V and GND. C3 remains on +3V3. Ten components are now in the assembly package. See MANUFACTURING_README.md and reports/PREORDER_REVIEW.md for the current configuration; older revision notes below are historical.

## Header move up 2 mm (2026-12-21)

J1 and J2, their visible labels and the approximate DE10-Nano body drawing moved 2 mm up in front view. New header centers: J1 (155.87, 96.77) mm; J2 (155.87, 33.27) mm. All 80 pin assignments, rotations and 63.50 mm spacing are preserved. Header signals rerouted; short J1 ground connection moved with the header. Two local GND stitches near U1 reconnect ground fill. All other components, mounting holes, logos, edge outline, schematic and BOM are unchanged. DRC is clean; Gerbers, drills and CPL are current. Earlier audits/scripts are historical. See reports/up2_validation.json.

## Header translation (2026-12-21)

J1 and J2 moved 10.00 mm left in component/top view. Both pad-array centers are now X=155.87 mm; Y remains 98.77 mm (J1) and 35.27 mm (J2). Header orientations and every pin assignment are unchanged. The DE10-Nano therefore moves left with them. Only header signal routing and affected ground connections changed; all other footprints, mounting holes, outline, schematic and BOM are preserved. Gerbers, drills, placement CSVs and CPL are refreshed. KiCad DRC reports zero violations, zero unconnected items and zero schematic-parity issues. See reports/left10_validation.json for the current audit; earlier revision-specific reports/scripts remain historical. Prior design is archived in reference/before_headers_left10.zip.

## Header orientation correction (2026-12-21)

J1 and J2 are rotated 180 degrees about their pad-array centers, from 90 to 270 degrees (KiCad may display -90). Both remain on F.Cu. All 80 hole centers, header centers and 63.50 mm spacing are unchanged. The top-view pin pattern now matches the prototype by translation alone: pin 1 at the lower left, pin 40 at the upper right, and J1 pin 38 / TFP_CLK one column left of pin 40. This supersedes earlier claims of physical prototype compatibility based only on pad-to-net checks.

The mismatch originated in the dual-header placement, before the parallel-port additions. J1 and J2 pad-to-net maps remain unchanged. Header routes were replaced, while slot-to-translator input routing, the regulator circuit, component placements other than the header rotations, and the board outline were preserved. A new GND stitch at (150, 48) mm reconnects the back-side pour enclosed by the new auxiliary routes.

The schematic and BOM are unchanged. Gerbers, drill files, placement CSVs, CPL, previews and checksums are refreshed. J1/J2 placement centers are unchanged; their CPL rotations are 270 degrees. The prior release is archived as reference/before_header_orientation_fix.zip. The independent audit checks physical coordinates as well as net assignments: scripts/audit_headers.py. See reports/header_orientation.png and HEADER_PINOUT.md.

A4000 video signals retain their prototype GPIO mapping. The five auxiliary signals remain on separate J2/GPIO0 pins, so they do not consume or remap A4000 J1 video pins. This correction does not implement A2000 clock recovery, digital blanking reconstruction, or machine selection in the FPGA. Existing approximate DE10 body/service guides are not a mechanical assembly qualification; verify the fitted module and connector clearance against the corrected pin-1 positions.


Separate two-translator variant of `../a2000_a4000`, created 2026-12-20.
Open **isevision_universal.kicad_pro** in KiCad 11.

## Changes

- Removed PD0–PD7, PSTROBE, ACK, BUSY, POUT and SEL connections. Their video-slot contacts remain physically present but unconnected, as do their former J2 pins.
- Removed translator **U4**, its 100 nF capacitor **C4**, and enable pull-up **R1**. Former J2 pin 17 (`AUX_ENABLE_N`) is unconnected.
- Retained C1, CDAC, C3, digital CSYNC and PIXELSW through spare channels of **U2**. Their slot contacts and J2 assignments are unchanged.
- U1 and U2 are **SN74CB3T16211DGGR / C2653275**, powered from regulated 3.3 V for the next batch. U3 is the TLV74333 regulator.
- Slot-to-translator video copper, J1 pad assignments, menu-button connection, mounting holes and outer outline are retained; header orientation and destination routing are corrected as described above; the connector relief is now 2.5 mm wide. Ground copper was refilled and reconnected; obsolete U4 supply branches were removed. Additional ground stitching connects the front/back pours.
- Auxiliary routes use 0.15 mm track width with 0.20 mm clearance. Existing input routing is retained; header destination routing is replaced.

## Retained auxiliary mapping

Slot names prefixed `A` mean connector 1; plain numbers mean connector 2.

| Signal | Slot pad | U2 input | U2 output | J2 pin |
|---|---|---:|---:|---:|
| C1_N | A34 | 5 | 51 | 4 |
| CDAC | 15 | 6 | 50 | 2 |
| C3_N | 17 | 7 | 48 | 40 |
| CSYNC_N | A14 | 9 | 47 | 6 |
| PIXELSW_N | A30 | 10 | 46 | 15 |

Former parallel J2 pins 38, 36, 34, 32, 28, 26, 24, 22, 20, 18, 16, 14 and 13 are unconnected. Pin 17 is also unconnected. The menu button remains on J2 pin 9.

## Interface behavior and outstanding hardware work

U2 enable pins 55/56 remain grounded, as on the source video interface. The five retained auxiliary signals are therefore **always connected while powered**; this variant does not retain U4's software-controlled isolation. FPGA clock/sync pins must remain inputs, and PIXELSW needs an explicit drive/arbitration policy before output use. No FPGA changes are included.

The inherited A2000 limitations still apply: connector-1 pin 28 is analog composite sync rather than A4000 digital BLANK; A2000 lacks C280; clock recovery, blanking reconstruction and machine selection require future core work. The reference is the later B2000-style slot, not every early A2000 revision. Mechanical fit, connector relief, header height and actual electrical operation still need hardware qualification. Do not treat clean design-rule reports as hardware qualification.

The [TI SN74CB3T16211 datasheet](https://www.ti.com/lit/ds/symlink/sn74cb3t16211.pdf) specifies a 2.3-3.6 V supply and supports 5 V to 3.3 V translation with a 3.3 V supply. The selected DGGR part is TSSOP-56. Legacy local symbol names containing CBTD describe the reused pin mapping; the populated part is SN74CB3T16211DGGR / C2653275.

## Validation and files

- `reports/final_drc.json`: zero violations, zero unconnected items, zero schematic parity issues after zone refill.
- `reports/erc.json`: zero schematic electrical-rule violations.
- `reports/validation.json`: independent physical header compatibility, retained input routing, connector, placement and SMD drill-overlap checks.
- `reports/board_top.png`, `reports/board_bottom.png`: unpopulated-board previews.
- `pin_mapping.csv`: retained auxiliary pin map.
- `Carrier.pretty`, `Prototype.kicad_sym`, and library tables: local editable libraries.
- `scripts/audit_variant.py`: independent audit; checks prototype pin geometry and the saved pre-correction PCB.

The delivered PCB and schematic are authoritative. Intermediate routing files and scripts are engineering records, not an idempotent regeneration workflow. The original `a2000_a4000` project is unchanged. Fabrication and assembly exports are supplied; see MANUFACTURING_README.md for the selected population and electrical limitations.

## Finger shoulder correction (2026-12-20)

The relief between contacts 35/36 and 41/42 is centered at x=110.24 mm and narrowed from 4.80 to 2.50 mm (walls x=108.99 and 111.49 mm). Both adjacent copper fingers now have a 1.67 mm horizontal margin to the cut edge, comparable to the existing 1.66–1.78 mm group-end margins. The contact centers, widths, pitch, routing, mounting holes and all other outline edges are unchanged. The relief depth was subsequently matched to the original right-hand relief (see below). The same margins apply on both board faces. This follows the supplied visual references; it is not a measured Video Toaster replica or a socket-fit qualification. Check the narrower relief against the actual A2000/A4000 socket before fabrication.

## Relief depth correction (2026-12-20)

The left relief now ends at y=125.93066 mm, matching the original right relief. Both are 8.64616 mm deep from the finger-board edge at y=134.57682 mm. The left relief was previously 9.98982 mm deep; its top was lowered by 1.34366 mm. Its 2.50 mm width and 1.67 mm adjacent copper margins remain unchanged. Pads, footprints, tracks and vias are unchanged. DRC and ERC were rerun after this outline correction.

## Ground fill gap correction (2026-12-20)

Added two GND stitching vias at (190, 50) and (199, 60) mm, 0.60 mm diameter / 0.30 mm drill, joining the back-side copper enclosed between the CSYNC and menu-button routes to the front ground plane. The enclosed area now has a ground connection and fills after zone refill. Existing signal routing, pads, board outline, clearances and island-removal settings are unchanged. DRC remains clear with no unconnected items or schematic parity issues.

## Front ground fill gap correction (2026-12-20)

Added four GND stitching vias at (137, 119), (160, 118), (172, 122), and (178.8, 119) mm, 0.60 mm diameter / 0.30 mm drill, joining the front-side copper enclosed below U1/U2 and above the edge fingers to the back ground plane. The enclosed area now has a ground connection and fills after zone refill. Existing signal routing, pads, board outline, clearances and island-removal settings are unchanged. DRC remains clear with no unconnected items or schematic parity issues.

## Menu connector relocation (2026-12-20)

Moved JButton1 exactly 20 mm right: pin 1 from (202, 91) to (222, 91) mm, pin 2 to (222, 93.54) mm. MENU silkscreen moved with it. Pin 1 remains MENU_BUTTON_N; pin 2 remains GND. Retained 2.54 mm pitch, 1.0 mm drill and existing angled-header footprint; a compatible vertical 1x02 header may use the same holes. Verify the chosen header body and mating cable in the physical assembly.

The board drawing places the approximate DE10-Nano right edge at x=211 mm. The relocated connector pin row is 11 mm beyond that edge, with 9.2 mm to the left edge of its existing courtyard. The angled-header courtyard ends at x=232.55 mm, leaving approximately 12.15 mm to the carrier edge. This is a comparison against the existing approximate drawing, not a measured assembly qualification.

The menu signal uses one new 0.60/0.30 mm via at (180.9917, 47.84) mm and a front-side route to the new connector; the old back-side branch was removed. Ground reconnects through the refilled planes. All other footprints, signal routing, stitching vias and outline geometry remain unchanged. DRC: zero violations, zero unconnected items, zero schematic parity issues.

## Manufacturing preparation (2026-12-20)

Added the reference-format gerber folder, ZIP, BOM and CPL workbooks. See MANUFACTURING_README.md for release status and export conventions. Converted C1/C2/C3 to 0805 land patterns to match the reference inventory and corrected C3 from 100 nF to 1 uF for the TLV74333 regulator output. C1 retains its 1.75 mm pad-center spacing with 1.0 x 1.45 mm pads to clear adjacent video tracks. C2 moved 0.15 mm right and rotated to 180 degrees; only its local 3.3 V branch and C1's short supply branch changed. All video and auxiliary routing remains unchanged. JButton1 now uses a vertical Wurth 61300211121 / C2915055 header with 1.10 mm drills. Its pin positions and nets are unchanged. DRC/ERC and the retained-video audit pass.

## Regulator restored for next batch (2026-12-20)

Restored U3, C3 (1 uF), and the original regulated +3V3 routing. U1/U2 are populated with SN74CB3T16211DGGR / C2653275 at the user's request. The direct-5 V supply bridge is removed. Connector geometry, menu-header position, ground-fill improvements and signal routing are retained. Gerbers, BOM and CPL are regenerated. This supersedes the direct-5 V and C3-removal revisions.

## CB3T inventory selection

U1/U2 now specify SN74CB3T16211DGGR / C2653275 from the user's inventory. U3, C3 and all routing remain unchanged. Schematic values, datasheet links, footprint values, BOM and fabrication/placement exports are synchronized. The prior regulated CBTD population is archived in reference/before_cb3t_inventory_update.zip.

## Universal silkscreen logo

Both board faces use the ISEVISION logo with AGA above ECS at its end, without a slash. Both rows use 2.5 mm letter height and matching overall widths. The original wordmark and URL are retained. Only the two logo footprints changed; copper, component placement, board outline, schematic, BOM and CPL are unchanged. Gerbers and board previews were regenerated. The preceding version is archived in reference/before_aga_ecs_no_slash.zip.

Removed the A2000 / A4000 - NO PARALLEL silkscreen label. All other PCB elements are unchanged. Gerbers regenerated; prior label version archived in reference/before_variant_label_removal.zip.

## C2 orientation

C2 now has 90-degree rotation, matching C1/C3, and is shifted 0.9 mm down to maintain clearance from the nearby power via and traces. Only its local +3V3 branch is rerouted; ground reconnects through the refilled pour. The CPL and manufacturing outputs are refreshed. Backup: reference/before_c2_rotation.zip.

## Logo and mounting-hole adjustment (2026-12-21)

LOGO1 and LOGO2 moved 5 mm left in front view (X=81 mm). Upper-left mounting hole H3 moved 7 mm right (X=83.63918 mm, Y=35 mm). DRC: zero violations, unconnected items, or schematic-parity issues. Gerbers, drill files, previews and order ZIP refreshed. Earlier placement audits describe their respective revisions.
Ground stitching vias rearranged into aligned rows with 30 mm horizontal spacing. All 11 connect front and back GND fills; DRC clean. Gerber and drill outputs refreshed.
J1 pad 11 ground detour replaced with a 5.51 mm route to a via just outside the header at X=143.17, Y=95.8 mm. Via joins both GND fills. DRC clean; manufacturing outputs refreshed.
The eleven open-area GND stitching vias are now between J1 and J2 in three staggered rows (4 / 3 / 4), with 25 mm horizontal and 17 mm vertical spacing. All connect both ground fills; DRC clean. Local chip and connector ground vias remain unchanged. Manufacturing files refreshed.
Removed redundant J1 pin 11 ground trace and its via. Pin 11 remains connected through the GND fill. DRC and schematic parity clean, with zero unconnected items. Fabrication files refreshed.

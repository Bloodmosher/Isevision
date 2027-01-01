# Pre-order review — ISEVISION AGA/ECS UNIVERSAL, Rev 1.0

Reviewed 2026-12-21 against the production files in boards/a2000_a4000_no_parallel. Updated after adding the authorized C4 input bypass capacitor.

## Result

The checks pass after adding C4: 1 µF 0805, CL21B105KBFNFNE / C318709, between U3 IN (+5V) and GND. C4 uses the same footprint and part as C3; its 5 V pad has a 2.43 mm connection to U3 IN. The regulator input-bypass recommendation from the earlier audit is resolved. C3 remains the output capacitor.

Source: [TI TLV743P datasheet, sections 8.1.1 and 9](https://www.ti.com/lit/ds/symlink/tlv743p.pdf).

## Checks completed

- Fresh KiCad DRC: zero violations, zero unconnected items, zero schematic-parity issues.
- Fresh schematic ERC: zero violations.
- All 80 physical J1/J2 positions verified against the opposite DE10 header orientations, including the 2 mm upward and 10 mm leftward moves.
- J1 retains all 28 prototype video assignments and its physical orientation by translation. Five A2000 auxiliary signals occupy J1 pads 21–25.
- Carrier pads 11/29 are GND; pads 12/30 remain NC on both headers. This matches the swapped odd/even numbering of the mating DE10 module. Neither module supply rail is tied to the carrier supply.
- Menu wiring verified: J3.1 to J2.9, mating GPIO0 physical 10 / AH3; J3.2 to GND.
- All 33 used translator channels verified against the device A/B pin pairing; U1/U2 VCC is +3V3 and both output enables are GND.
- U3 SOT-23 pinout checked: IN and EN to +5V, OUT to +3V3, GND to GND, NC unconnected. C1/C2 are 100 nF, C3 is the 1 µF output capacitor, and C4 is the 1 µF input capacitor.
- BOM and CPL contain matching sets of ten components. Coordinates were calculated independently from the PCB; header centers and rotations match. J1 center is (155.87, 96.77) mm, J2 center is (155.87, 33.27) mm in KiCad. CPL exports Y with the opposite sign.
- U1/U2 selection is SN74CB3T16211DGGR / C2653275. J3 selection is the vertical Wurth 61300211121 / C2915055; its 1.10 mm holes match the manufacturer pattern.
- Schematic title and revision are ISEVISION AGA/ECS UNIVERSAL and 1.0.
- The current release manifest entries matched their hashes. All 14 ZIP members matched the gerber folder. Nine fresh Gerber layers and both fresh drill files matched the released manufacturing geometry after removing only timestamp lines.
- Minimum routed track width is 0.15 mm; minimum via drill is 0.30 mm; nominal PCB thickness is 1.6 mm.

## Order and assembly checks that remain external

Use the current gerber-isevision_universal.zip, isevision_universal-BOM.xlsx and isevision_universal-CPL.xlsx in the board folder. Confirm the intended card-edge finish and bevel with the fabricator; they are order settings, not fully specified by the copper files. JLCPCB documents ENIG/gold-finger selection, bevel clearance, and mask-opening requirements: https://jlcpcb.com/help/article/jlcpcb-gold-fingers.

J1/J2 use the user-confirmed reference inventory code C9900042050. Verify the supplied tall 2x20 sockets and pin-1 orientations in the assembler preview; this review cannot inspect account inventory or the assembler's library rotation conventions. Both are on the top side, J1 rotation 270 degrees and J2 rotation 90 degrees.

DRC and file consistency do not demonstrate mechanical insertion into an actual A2000/A4000, assembled DE10 clearance, signal integrity, supply sequencing, or FPGA operation. The DE10 body drawing remains approximate. A2000-specific clock recovery/blanking/selection logic is outside this PCB audit.

Evidence: preorder_drc.json, preorder_erc.json, preorder_independent_audit.json.

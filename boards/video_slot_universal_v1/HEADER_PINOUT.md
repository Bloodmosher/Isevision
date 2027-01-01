<!--
SPDX-FileCopyrightText: 2027 Isevision project
SPDX-License-Identifier: MIT
-->

# Universal carrier GPIO pinout

Component/top view: J1 pad 1 is lower left; J2 pad 1 is upper right. Their orientations differ by 180 degrees, matching the DE10 GPIO1 and GPIO0 connectors. Each carrier socket pair swaps odd/even numbering relative to the mating module.

## Power and menu

Both headers: carrier pads 11/29 connect to module GND pins 12/30. Carrier pads 12/30 are NC and mate with module 5 V / 3.3 V pins 11/29.

Menu: J2 pad 9 -> GPIO0 physical pin 10 -> GPIO_0[9] -> PIN_AH3. Existing FPGA constraints:

```tcl
set_location_assignment PIN_AH3 -to MENU_BUTTON_N
set_instance_assignment -name IO_STANDARD "3.3-V LVTTL" -to MENU_BUTTON_N
set_instance_assignment -name WEAK_PULL_UP_RESISTOR ON -to MENU_BUTTON_N
```

## Auxiliary signals

| Signal | J1 pad | DE10 physical pin | FPGA GPIO |
|---|---:|---:|---|
| C1_N | 21 | 22 | GPIO_1[19] |
| CDAC | 22 | 21 | GPIO_1[18] |
| C3_N | 23 | 24 | GPIO_1[21] |
| CSYNC_N | 24 | 23 | GPIO_1[20] |
| PIXELSW_N | 25 | 26 | GPIO_1[23] |

J2 former auxiliary pads 2, 4, 6, 15 and 40 remain NC. J1 video assignments retain the prototype mapping. Auxiliary signals use ordinary GPIO, not dedicated PLL-reference pins. A2000 clock recovery, blanking reconstruction and machine selection still require FPGA work.

## Full physical map

Coordinates are in the carrier top view. Module physical numbering is verified against the user-supplied Terasic DE10-Nano GPIO diagram, including its opposite pin-1 ends.

| Header | Carrier pad | Module physical pin | GPIO / supply | Net | X (mm) | Y (mm) |
|---|---:|---:|---|---|---:|---:|
| J1 | 1 | 2 | GPIO_1[1] | /TFP_B2 | 131.74 | 98.04 |
| J1 | 2 | 1 | GPIO_1[0] | /TFP_B3 | 131.74 | 95.50 |
| J1 | 3 | 4 | GPIO_1[3] | /TFP_B0 | 134.28 | 98.04 |
| J1 | 4 | 3 | GPIO_1[2] | /TFP_B1 | 134.28 | 95.50 |
| J1 | 5 | 6 | GPIO_1[5] | /TFP_G2 | 136.82 | 98.04 |
| J1 | 6 | 5 | GPIO_1[4] | /TFP_G3 | 136.82 | 95.50 |
| J1 | 7 | 8 | GPIO_1[7] | /TFP_G1 | 139.36 | 98.04 |
| J1 | 8 | 7 | GPIO_1[6] | /TFP_G0 | 139.36 | 95.50 |
| J1 | 9 | 10 | GPIO_1[9] | /TFP_R3 | 141.90 | 98.04 |
| J1 | 10 | 9 | GPIO_1[8] | /TFP_R2 | 141.90 | 95.50 |
| J1 | 11 | 12 | GND | GND | 144.44 | 98.04 |
| J1 | 12 | 11 | 5V | NC | 144.44 | 95.50 |
| J1 | 13 | 14 | GPIO_1[11] | /TFP_B5 | 146.98 | 98.04 |
| J1 | 14 | 13 | GPIO_1[10] | /TFP_B6 | 146.98 | 95.50 |
| J1 | 15 | 16 | GPIO_1[13] | /TFP_G5 | 149.52 | 98.04 |
| J1 | 16 | 15 | GPIO_1[12] | /TFP_G6 | 149.52 | 95.50 |
| J1 | 17 | 18 | GPIO_1[15] | /TFP_R6 | 152.06 | 98.04 |
| J1 | 18 | 17 | GPIO_1[14] | /TFP_G4 | 152.06 | 95.50 |
| J1 | 19 | 20 | GPIO_1[17] | /TFP_R4 | 154.60 | 98.04 |
| J1 | 20 | 19 | GPIO_1[16] | /TFP_R5 | 154.60 | 95.50 |
| J1 | 21 | 22 | GPIO_1[19] | /AUX_C1_N | 157.14 | 98.04 |
| J1 | 22 | 21 | GPIO_1[18] | /AUX_CDAC | 157.14 | 95.50 |
| J1 | 23 | 24 | GPIO_1[21] | /AUX_C3_N | 159.68 | 98.04 |
| J1 | 24 | 23 | GPIO_1[20] | /AUX_CSYNC_N | 159.68 | 95.50 |
| J1 | 25 | 26 | GPIO_1[23] | /AUX_PIXELSW_N | 162.22 | 98.04 |
| J1 | 26 | 25 | GPIO_1[22] | /TFP_BLANK | 162.22 | 95.50 |
| J1 | 27 | 28 | GPIO_1[25] | NC | 164.76 | 98.04 |
| J1 | 28 | 27 | GPIO_1[24] | /TFP__VSYNC | 164.76 | 95.50 |
| J1 | 29 | 30 | GND | GND | 167.30 | 98.04 |
| J1 | 30 | 29 | 3V3 | NC | 167.30 | 95.50 |
| J1 | 31 | 32 | GPIO_1[27] | NC | 169.84 | 98.04 |
| J1 | 32 | 31 | GPIO_1[26] | /TFP__HSYNC | 169.84 | 95.50 |
| J1 | 33 | 34 | GPIO_1[29] | NC | 172.38 | 98.04 |
| J1 | 34 | 33 | GPIO_1[28] | /TFP_R7 | 172.38 | 95.50 |
| J1 | 35 | 36 | GPIO_1[31] | /TFP_G7 | 174.92 | 98.04 |
| J1 | 36 | 35 | GPIO_1[30] | /TFP_B7 | 174.92 | 95.50 |
| J1 | 37 | 38 | GPIO_1[33] | /TFP_B4 | 177.46 | 98.04 |
| J1 | 38 | 37 | GPIO_1[32] | /TFP_CLK | 177.46 | 95.50 |
| J1 | 39 | 40 | GPIO_1[35] | /TFP_R0 | 180.00 | 98.04 |
| J1 | 40 | 39 | GPIO_1[34] | /TFP_R1 | 180.00 | 95.50 |
| J2 | 1 | 2 | GPIO_0[1] | NC | 180.00 | 32.00 |
| J2 | 2 | 1 | GPIO_0[0] | NC | 180.00 | 34.54 |
| J2 | 3 | 4 | GPIO_0[3] | NC | 177.46 | 32.00 |
| J2 | 4 | 3 | GPIO_0[2] | NC | 177.46 | 34.54 |
| J2 | 5 | 6 | GPIO_0[5] | NC | 174.92 | 32.00 |
| J2 | 6 | 5 | GPIO_0[4] | NC | 174.92 | 34.54 |
| J2 | 7 | 8 | GPIO_0[7] | NC | 172.38 | 32.00 |
| J2 | 8 | 7 | GPIO_0[6] | NC | 172.38 | 34.54 |
| J2 | 9 | 10 | GPIO_0[9] | MENU_BUTTON_N | 169.84 | 32.00 |
| J2 | 10 | 9 | GPIO_0[8] | NC | 169.84 | 34.54 |
| J2 | 11 | 12 | GND | GND | 167.30 | 32.00 |
| J2 | 12 | 11 | 5V | NC | 167.30 | 34.54 |
| J2 | 13 | 14 | GPIO_0[11] | NC | 164.76 | 32.00 |
| J2 | 14 | 13 | GPIO_0[10] | NC | 164.76 | 34.54 |
| J2 | 15 | 16 | GPIO_0[13] | NC | 162.22 | 32.00 |
| J2 | 16 | 15 | GPIO_0[12] | NC | 162.22 | 34.54 |
| J2 | 17 | 18 | GPIO_0[15] | NC | 159.68 | 32.00 |
| J2 | 18 | 17 | GPIO_0[14] | NC | 159.68 | 34.54 |
| J2 | 19 | 20 | GPIO_0[17] | NC | 157.14 | 32.00 |
| J2 | 20 | 19 | GPIO_0[16] | NC | 157.14 | 34.54 |
| J2 | 21 | 22 | GPIO_0[19] | NC | 154.60 | 32.00 |
| J2 | 22 | 21 | GPIO_0[18] | NC | 154.60 | 34.54 |
| J2 | 23 | 24 | GPIO_0[21] | NC | 152.06 | 32.00 |
| J2 | 24 | 23 | GPIO_0[20] | NC | 152.06 | 34.54 |
| J2 | 25 | 26 | GPIO_0[23] | NC | 149.52 | 32.00 |
| J2 | 26 | 25 | GPIO_0[22] | NC | 149.52 | 34.54 |
| J2 | 27 | 28 | GPIO_0[25] | NC | 146.98 | 32.00 |
| J2 | 28 | 27 | GPIO_0[24] | NC | 146.98 | 34.54 |
| J2 | 29 | 30 | GND | GND | 144.44 | 32.00 |
| J2 | 30 | 29 | 3V3 | NC | 144.44 | 34.54 |
| J2 | 31 | 32 | GPIO_0[27] | NC | 141.90 | 32.00 |
| J2 | 32 | 31 | GPIO_0[26] | NC | 141.90 | 34.54 |
| J2 | 33 | 34 | GPIO_0[29] | NC | 139.36 | 32.00 |
| J2 | 34 | 33 | GPIO_0[28] | NC | 139.36 | 34.54 |
| J2 | 35 | 36 | GPIO_0[31] | NC | 136.82 | 32.00 |
| J2 | 36 | 35 | GPIO_0[30] | NC | 136.82 | 34.54 |
| J2 | 37 | 38 | GPIO_0[33] | NC | 134.28 | 32.00 |
| J2 | 38 | 37 | GPIO_0[32] | NC | 134.28 | 34.54 |
| J2 | 39 | 40 | GPIO_0[35] | NC | 131.74 | 32.00 |
| J2 | 40 | 39 | GPIO_0[34] | NC | 131.74 | 34.54 |

#!/bin/sh
# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
# See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

set -eu
cd "$(dirname "$0")/.."
R=${IVERILOG_ROOT:-/mnt/c/fpga/de10/save/092726-1_pem_1.24/output_files/execution_latency_audit/simulator/root/usr}
D=core
mkdir -p build/$D
for pal in 0 1; do
 for skew in -15 -10 -5 0 5 10 15; do
  for recover in 0 1; do
   "$R/bin/iverilog" -B "$R/lib/x86_64-linux-gnu/ivl" -g2012 -s tb_origin -Ptb_origin.PAL=$pal -Ptb_origin.HS_SKEW=$skew -Ptb_origin.RECOVER=$recover -o build/$D/origin.vvp tests/tb_origin.sv $D/legacy_picture_inputs.sv
   "$R/bin/vvp" -M "$R/lib/x86_64-linux-gnu/ivl" build/$D/origin.vvp
  done
 done
done

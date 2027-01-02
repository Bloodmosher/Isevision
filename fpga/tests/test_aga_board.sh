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
# Exclude original pipeline/scanout modules in favor of the universal versions.
FILES=$(find rtl -name '*.sv' ! -name isevision_fb_protocol_pipeline.sv ! -name isevision_fb_protocol_scanout.sv)
"$R/bin/iverilog" -B "$R/lib/x86_64-linux-gnu/ivl" -g2012 -s tb_aga_board -Ptb_aga_board.AUTO_HORIZONTAL=0 -Ptb_aga_board.CONCURRENT=1 -Ptb_aga_board.REAL_TAIL=1 -Ptb_aga_board.PAD_TAIL=2 -o build/$D/aga-board.vvp tests/tb_aga_board.sv $D/ecs_isevision_fb*.sv $D/isevision_fb_protocol_pipeline.sv $D/isevision_fb_protocol_scanout.sv $FILES /mnt/c/intelFPGA_lite/24.1std/quartus/eda/sim_lib/altera_mf.v
"$R/bin/vvp" -M "$R/lib/x86_64-linux-gnu/ivl" build/$D/aga-board.vvp > build/$D/aga-board-test.log
cat build/$D/aga-board-test.log

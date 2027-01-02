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
"$R/bin/iverilog" -B "$R/lib/x86_64-linux-gnu/ivl" -g2012 -s tb_ecs_board -Ptb_ecs_board.AUTO_HORIZONTAL=1 -Ptb_ecs_board.CONCURRENT=1 -Ptb_ecs_board.REAL_TAIL=1 -Ptb_ecs_board.PAD_TAIL=2 -o build/$D/ecs-board.vvp tests/tb_ecs_board.sv $D/ecs_isevision_fb*.sv $D/isevision_fb_protocol_pipeline.sv $D/isevision_fb_protocol_scanout.sv $FILES /mnt/c/intelFPGA_lite/24.1std/quartus/eda/sim_lib/altera_mf.v
"$R/bin/vvp" -M "$R/lib/x86_64-linux-gnu/ivl" build/$D/ecs-board.vvp > build/$D/ecs-board-test.log
cat build/$D/ecs-board-test.log
for pal in 0 1; do
 "$R/bin/iverilog" -B "$R/lib/x86_64-linux-gnu/ivl" -g2012 -s tb_ecs_pixelsw -Ptb_ecs_pixelsw.PAL=$pal -o build/$D/ecs-pixelsw.vvp tests/tb_ecs_pixelsw.sv $D/legacy_picture_inputs.sv
 "$R/bin/vvp" -M "$R/lib/x86_64-linux-gnu/ivl" build/$D/ecs-pixelsw.vvp > build/$D/ecs-pixelsw$pal-test.log
 cat build/$D/ecs-pixelsw$pal-test.log
 "$R/bin/iverilog" -B "$R/lib/x86_64-linux-gnu/ivl" -g2012 -s tb_frontend -Ptb_frontend.PAL=$pal -Ptb_frontend.TRANSPARENT=1 -o build/$D/ecs-front.vvp tests/tb_frontend.sv $D/legacy_frontend.sv $D/legacy_picture_inputs.sv $D/legacy_capture_packets.sv $D/legacy_field_tags.sv $D/capture_recovery_monitor.sv
 "$R/bin/vvp" -M "$R/lib/x86_64-linux-gnu/ivl" build/$D/ecs-front.vvp > build/$D/ecs-front$pal-test.log
 cat build/$D/ecs-front$pal-test.log
done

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
mkdir -p build/$D
run() {
 name=$1; top=$2; shift 2
 "$R/bin/iverilog" -B "$R/lib/x86_64-linux-gnu/ivl" -g2012 -s "$top" -o "build/$D/$name.vvp" "$@"
 "$R/bin/vvp" -M "$R/lib/x86_64-linux-gnu/ivl" "build/$D/$name.vvp" > "build/$D/$name-test.log"
 cat "build/$D/$name-test.log"
}
run detect tb_detect tests/tb_detect.sv $D/universal_detect.sv
run rate tb_rate_match tests/tb_rate_match.sv $D/video_rate_match.sv rtl/video_pll_programmer.sv
run rate-recovery tb_recovery_rate tests/tb_recovery_rate.sv $D/video_rate_match.sv
run output-clock tb_output_clock tests/tb_output_clock.sv rtl/video_clock_control.sv rtl/video_clock_gate.sv
run effects-menu tb_effects_menu tests/tb_effects_menu.sv rtl/video_menu_control.sv
run settings tb_settings_effects tests/tb_settings_effects.sv rtl/video_settings_link.sv
run pixelsw tb_pixelsw tests/tb_pixelsw.sv $D/amiga_capture_packets.sv $D/video_scanout_filtered.sv $D/isevision_fb_protocol_scanout.sv rtl/video_integer_geometry.sv
for pal in 0 1; do
 run frontend$pal tb_frontend -Ptb_frontend.PAL=$pal tests/tb_frontend.sv $D/legacy_frontend.sv $D/legacy_picture_inputs.sv $D/legacy_capture_packets.sv $D/legacy_field_tags.sv $D/capture_recovery_monitor.sv
done

bash tests/test_isevision_fb_inactive.sh

run mode-copies tb_mode_copies tests/tb_mode_copies.sv

bash tests/test_origin.sh > build/core/origin-test.log
cat build/core/origin-test.log

bash tests/test_geometry_schedule.sh

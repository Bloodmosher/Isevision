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
run capture-recovery tb_capture_recovery tests/tb_capture_recovery.sv $D/amiga_capture_packets.sv $D/capture_recovery_monitor.sv
run cadence tb_rolling_cadence tests/tb_rolling_cadence.sv rtl/video_field_pool.sv
run pal-memory tb_pal_memory tests/tb_pal_memory.sv rtl/video_memory_rolling.sv rtl/video_field_pool.sv rtl/hps_memory_port.sv rtl/avalon_burst_master.sv
for pal in 0 1; do
 run interlace$pal tb_interlace -Ptb_interlace.PAL=$pal -Ptb_interlace.PAL_CLOCK=$pal tests/tb_interlace.sv $D/legacy_picture_inputs.sv $D/legacy_capture_packets.sv $D/legacy_field_tags.sv rtl/video_field_pool.sv
done
run margin tb_sampling_margin -Ptb_sampling_margin.SKEW=10 tests/tb_sampling_margin.sv $D/legacy_picture_inputs.sv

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
 "$R/bin/iverilog" -B "$R/lib/x86_64-linux-gnu/ivl" -g2012 -s tb_ecs_sampler_replay -Ptb_ecs_sampler_replay.PAL_CLOCK=$pal -o build/$D/ecs-sampler$pal.vvp tests/tb_ecs_sampler_replay.sv $D/ecs_isevision_fb*.sv $D/legacy_picture_inputs.sv $(find rtl -name '*.sv')
 "$R/bin/vvp" -M "$R/lib/x86_64-linux-gnu/ivl" build/$D/ecs-sampler$pal.vvp > build/$D/ecs-sampler$pal-test.log
 cat build/$D/ecs-sampler$pal-test.log
done

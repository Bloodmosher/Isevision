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
run geometry-schedule tb_geometry_schedule tests/tb_geometry_schedule.sv rtl/video_integer_geometry.sv

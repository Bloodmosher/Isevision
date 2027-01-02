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
# -i omits unused memory/CDC engines; their output interface is forced by this boundary test.
"$R/bin/iverilog" -B "$R/lib/x86_64-linux-gnu/ivl" -g2012 -i -s tb_isevision_fb_inactive -o build/$D/isevision_fb-inactive.vvp tests/tb_isevision_fb_inactive.sv $D/isevision_fb_protocol_pipeline.sv $D/isevision_fb_protocol_scanout.sv rtl/reset_release.sv
"$R/bin/vvp" -M "$R/lib/x86_64-linux-gnu/ivl" build/$D/isevision_fb-inactive.vvp > build/$D/isevision_fb-inactive-test.log
cat build/$D/isevision_fb-inactive-test.log

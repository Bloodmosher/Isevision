#!/bin/sh
# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
set -eu
cd "$(dirname "$0")/.."
R=/mnt/c/fpga/de10/save/092726-1_pem_1.24/output_files/execution_latency_audit/simulator/root/usr
"$R/bin/iverilog" -B "$R/lib/x86_64-linux-gnu/ivl" -g2012 -s tb_command_mask -o build/core/command-mask.vvp tests/tb_command_mask.sv core/amiga_capture_packets.sv core/video_scanout_filtered.sv core/isevision_fb_protocol_scanout.sv rtl/video_integer_geometry.sv
"$R/bin/vvp" -M "$R/lib/x86_64-linux-gnu/ivl" build/core/command-mask.vvp > build/core/command-mask-test.log
cat build/core/command-mask-test.log

#!/bin/sh
# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
set -eu
cd "$(dirname "$0")/.."
R=/mnt/c/fpga/de10/save/092726-1_pem_1.24/output_files/execution_latency_audit/simulator/root/usr
"$R/bin/iverilog" -B "$R/lib/x86_64-linux-gnu/ivl" -g2012 -s tb_ecs_control_alignment -o build/core/ecs-alignment.vvp tests/tb_ecs_control_alignment.sv core/ecs_isevision_fb_live_control.sv rtl/isevision_fb_transport_receiver.sv
"$R/bin/vvp" -M "$R/lib/x86_64-linux-gnu/ivl" build/core/ecs-alignment.vvp > build/core/ecs-alignment-test.log
cat build/core/ecs-alignment-test.log

#!/bin/sh
# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
set -eu
cd "$(dirname "$0")/.."
R=/mnt/c/fpga/de10/save/092726-1_pem_1.24/output_files/execution_latency_audit/simulator/root/usr
failed=0
for phase in 0 5 10 15 20 25 30 35 40 45 50 55 60 65; do
 "$R/bin/iverilog" -B "$R/lib/x86_64-linux-gnu/ivl" -g2012 -s tb_ecs_sampler_phase -Ptb_ecs_sampler_phase.PHASE_NS=$phase -o build/core/ecs-phase.vvp tests/tb_ecs_sampler_phase.sv core/ecs_isevision_fb*.sv core/legacy_picture_inputs.sv $(find rtl -name '*.sv') 2> build/core/ecs-phase-compile.log
 if "$R/bin/vvp" -M "$R/lib/x86_64-linux-gnu/ivl" build/core/ecs-phase.vvp > build/core/ecs-phase-$phase.log; then echo "PHASE $phase PASS"; else failed=1; echo "PHASE $phase FAIL"; tail -n 2 build/core/ecs-phase-$phase.log; fi
done
# Exploratory phase sweep; any failing case must produce a failing exit code.
exit "$failed"

#!/bin/sh
# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/core
for suite in universal regression ecs_isevision_fb ecs_board aga_board ecs_sampler ecs_aux_palette; do
    echo "Running $suite"
    bash "tests/test_$suite.sh" > "build/core/suite-$suite.log" 2>&1 || {
        tail -n 30 "build/core/suite-$suite.log"
        exit 1
    }
    tail -n 3 "build/core/suite-$suite.log"
done

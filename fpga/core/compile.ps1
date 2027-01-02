# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
# See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

$ErrorActionPreference = 'Continue'
Set-Location (Split-Path $PSScriptRoot -Parent)
$env:KMP_AFFINITY='disabled'
$env:OMP_NUM_THREADS='1'
$quartusBin='C:\intelFPGA_lite\24.1std\quartus\bin64'
New-Item -ItemType Directory -Force build/core | Out-Null
& "$quartusBin\quartus_map.exe" --read_settings_files=on --write_settings_files=off isevision *> build/core/map.log
if ($LASTEXITCODE -ne 0) { throw 'Synthesis failed' }
& "$quartusBin\quartus_fit.exe" --read_settings_files=on --write_settings_files=off isevision --parallel=1 *> build/core/fit_affinity_retry.log
if ($LASTEXITCODE -ne 0) { throw 'Fitter failed' }
& "$quartusBin\quartus_asm.exe" --read_settings_files=on --write_settings_files=off isevision *> build/core/asm.log
if ($LASTEXITCODE -ne 0) { throw 'Assembler failed' }
& "$quartusBin\quartus_sta.exe" isevision *> build/core/sta.log
if ($LASTEXITCODE -ne 0) { throw 'Timing analyzer failed' }
& "$quartusBin\quartus_sta.exe" -t core/audit.tcl *> build/core/audit.log
if ($LASTEXITCODE -ne 0) { throw 'Audit failed' }


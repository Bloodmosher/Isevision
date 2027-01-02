# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
# See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

# Sticky memory failure crosses into the title diagnostic capture domain.
set title_fault_stage [get_registers -nowarn {*live_title*title_mem_fault_sync[0]}]
if {[get_collection_size $title_fault_stage] != 1} {error "Missing title fault synchronizer"}
set_false_path -to $title_fault_stage
# Early capture-RAM release is enabled only in this build. Its late failure
# flag is sticky and crosses through three capture-clock registers.
set title_late_failure_stage [get_registers -nowarn {*game_stream*pipeline*capture*failure_sync[0]}]
if {[get_collection_size $title_late_failure_stage] != 2} {error "Missing late failure synchronizers"}
set_false_path -to $title_late_failure_stage

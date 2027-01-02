# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
# See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

# Dedicated single-bit CDC first stages for the experimental game pipeline.
# Payloads and dual-clock RAM ownership use the existing cdc_mailbox protocol.
foreach pattern {{*game_stream*init_cap[0]} {*game_stream*pipeline*fault_sync[0]} {*game_stream*pipeline*source_fault_sync[0]}} {
 set targets [get_registers -nowarn $pattern]
 if {[get_collection_size $targets] > 0} {set_false_path -to $targets}
}

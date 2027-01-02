# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
# See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

# First-stage asynchronous inputs only. Mailbox payloads use existing video.sdc bounds.
foreach pattern {*carrier_log*gp_meta[*] *carrier_log*pin_meta[*]} {
 set targets [get_registers -nowarn $pattern]
 if {[get_collection_size $targets] > 0} {set_false_path -to $targets}
}

foreach pattern {*sample_probe*gp_meta[*]} {
 set targets [get_registers -nowarn $pattern]
 if {[get_collection_size $targets] > 0} {set_false_path -to $targets}
}
# Only the first passive asynchronous observation stages are excepted.
# Their retiming and every live capture path retain normal setup/hold checks.
foreach pattern {*sample_probe*sense_rise[*] *sample_probe*sense_fall[*] *sample_probe*arm_sync[0]} {
 set targets [get_registers -nowarn $pattern]
 if {[get_collection_size $targets] > 0} {set_false_path -to $targets}
}

foreach pattern {*machine_detector*clock_sync[0] *machine_detector*cdac_sync[0] *aga_mem[0] *detected_mem[0] *legacy_lock[0] *legacy_mode_meta[*]} {
 set targets [get_registers -nowarn $pattern]
 if {[get_collection_size $targets]>0} {set_false_path -to $targets}
}
foreach pattern {*legacy_front*capture_inputs*input_sample[*] *legacy_front*capture_inputs*input_fall[*]} {
 set_false_path -to [get_registers $pattern]
}

foreach pattern {*machine_detector*clock_sync[0] *machine_detector*cdac_sync[0] *aga_mem[0] *detected_mem[0] *legacy_lock[0] *legacy_mode_meta[*]} {
 set targets [get_registers -nowarn $pattern]
 if {[get_collection_size $targets]>0} {set_false_path -to $targets}
}
foreach pattern {*legacy_front*capture_inputs*input_sample[*] *legacy_front*capture_inputs*input_fall[*]} {
 set_false_path -to [get_registers $pattern]
}

# Memory-to-pixel display enable: only the first synchronizer stage is asynchronous.
set_false_path -to [get_registers {*game_stream*pipeline*display_enable_sync[0]}]

# Geometry writes outh in state 4 and bottom in state 6. This source is
# therefore stable for two clock periods before bottom captures it.
# Do not relax top->bottom or live output-mode/control paths (one cycle).
set geometry_height [get_registers {*woven_output*geometry*outh[*]}]
set geometry_bottom [get_registers {*woven_output*geometry*bottom[*]}]
if {[get_collection_size $geometry_height] == 0 || [get_collection_size $geometry_bottom] == 0} {
 error "Geometry height/bottom multicycle endpoints absent"
}
set_multicycle_path -setup -end 2 -from $geometry_height -to $geometry_bottom
set_multicycle_path -hold -end 1 -from $geometry_height -to $geometry_bottom

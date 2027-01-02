# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
# See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

set effects_qsf [open isevision.qsf r]
set effects_enabled [regexp {set_parameter -name BLOOM_ADJUST 1} [read $effects_qsf]]
close $effects_qsf
file mkdir build/core/audit
file mkdir build/core/audit/samplers
project_open isevision
create_timing_netlist
read_sdc
update_timing_netlist
report_clocks -file build/core/audit/video_clocks.txt
report_timing -setup -multi_corner -npaths 20 -detail full_path -file build/core/audit/video_setup.txt
report_timing -hold -multi_corner -npaths 20 -detail full_path -file build/core/audit/video_hold.txt
report_timing -recovery -npaths 12 -detail full_path -file build/core/audit/video_recovery.txt
report_timing -removal -npaths 12 -detail full_path -file build/core/audit/video_removal.txt
report_ucp -file build/core/audit/video_unconstrained.txt
report_exceptions -file build/core/audit/video_exceptions.txt

report_net_delay -nworst 40 -multi_corner -file build/core/audit/video_net_delay.txt

# Explicitly load each corner; -multi_corner alone does not create missing models.
foreach corner {{slow 100} {slow -40} {fast 100} {fast -40}} {
    lassign $corner model temperature
    set_operating_conditions -model $model -temperature $temperature -voltage 1100
    update_timing_netlist
    set suffix "${model}_${temperature}"
    report_net_delay -nworst 40 -file "build/core/audit/video_net_delay_${suffix}.txt"
    report_timing -setup -npaths 5 -detail full_path -file "build/core/audit/video_setup_${suffix}.txt"
    report_timing -hold -npaths 5 -detail full_path -file "build/core/audit/video_hold_${suffix}.txt"
    foreach check {recovery removal} {
     report_timing -$check -npaths 5 -detail full_path -file "build/core/audit/video_${check}_${suffix}.txt"
    }
    foreach check {setup hold} {
     report_timing -$check -from [get_registers {*legacy_front*capture_inputs*input_sample[*]}] -to [get_registers {*legacy_front*capture_inputs*aligned_sample[*]}] -npaths 4 -detail full_path -file "build/core/audit/samplers/picture_${check}_${suffix}.txt"
    }
    foreach check {setup hold} {
     report_timing -$check -from [get_registers {*legacy_front*capture_inputs*input_fall[*]}] -to [get_registers {*legacy_front*capture_inputs*aligned_fall[*]}] -npaths 4 -detail full_path -file "build/core/audit/samplers/picture_fall_${check}_${suffix}.txt"
    }

    file mkdir build/core/audit/ecs_pixelsw
    foreach check {setup hold} {
      report_timing -$check -from [get_registers {*legacy_front*capture_inputs*input_sample[15]}] -to [get_registers {*legacy_front*capture_inputs*aligned_sample[15]}] -npaths 1 -detail full_path -file "build/core/audit/ecs_pixelsw/rise_${check}_${suffix}.txt"
      report_timing -$check -from [get_registers {*legacy_front*capture_inputs*input_fall[13]}] -to [get_registers {*legacy_front*capture_inputs*aligned_fall[13]}] -npaths 1 -detail full_path -file "build/core/audit/ecs_pixelsw/fall_${check}_${suffix}.txt"
    }

}

if {[get_collection_size [get_registers -nowarn {*normal_rate*rate_match*update_count[*]}]] != 32} {error "Adaptive rate matcher absent"}
if {[get_collection_size [get_registers -nowarn {*machine_detector*ready}]] != 1} {error "Machine detector absent"}
foreach corner {{slow 100} {slow -40} {fast 100} {fast -40}} {
 lassign $corner model temperature
 set_operating_conditions -model $model -temperature $temperature -voltage 1100
 update_timing_netlist
 foreach check {setup hold} {
  report_timing -$check -from [get_ports {GPIO_1[*]}] -to [get_registers {capture_inputs|input_sample[3]}] -npaths 1 -detail full_path -file "build/core/audit/native_blank_${check}_${model}_${temperature}.txt"
  report_timing -$check -from [get_registers {capture_inputs|input_sample[3]}] -to [get_registers {capture_inputs|aligned_sample[3]}] -npaths 1 -detail full_path -file "build/core/audit/native_retime_${check}_${model}_${temperature}.txt"
  report_timing -$check -from [get_ports {GPIO_1[23]}] -to [get_registers {*capture_inputs*pixelsw_sample}] -npaths 1 -detail full_path -file "build/core/audit/native_pixelsw_${check}_${model}_${temperature}.txt"
 }
}
if {[get_collection_size [get_registers -nowarn {*game_stream*pipeline*display_enable_sync[*]}]] != 3} {error "Isevision_framebuffer display-enable synchronizer absent"}
if {[get_collection_size [get_registers -nowarn {*game_stream*pipeline*display_enable_frame}]] != 1} {error "Isevision_framebuffer frame enable absent"}
foreach mode_driver {output_mode_scaler output_mode_refresh} {
 if {[get_collection_size [get_registers -nowarn $mode_driver]] != 1} {error "Local output-mode driver absent: $mode_driver"}
}
if {[get_collection_size [get_registers -nowarn {*legacy_front*capture_inputs*line_pairs[*]}]] != 8} {error "Source-clock row counter absent"}
file mkdir build/core/audit/geometry
foreach corner {{slow 100} {slow -40} {fast 100} {fast -40}} {
 lassign $corner model temperature
 set_operating_conditions -model $model -temperature $temperature -voltage 1100
 update_timing_netlist
 foreach endpoint {top bottom} {
  foreach check {setup hold} {
   report_timing -$check -from [get_registers {*woven_output*geometry*outh[*]}] -to [get_registers "*woven_output*geometry*${endpoint}\[*\]"] -npaths 1 -detail full_path -file "build/core/audit/geometry/${endpoint}_${check}_${model}_${temperature}.txt"
  }
 }
}
puts "UNIVERSAL ADAPTIVE CAPTURE VERIFIED"
project_close -dont_export_assignments

# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
# See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

# Single-bit rendering policy crosses into the frame-snapshot domain.
set policy_stage [get_registers -nowarn {*game_stream*title_policy_sync[0]}]
if {[get_collection_size $policy_stage] != 1} {error "Missing common protocol policy synchronizer"}
set_false_path -to $policy_stage
set_net_delay -from [get_registers {*game_stream*title_policy}] -to $policy_stage -max 5.0
set command_first [get_registers -nowarn {*command_visibility*renew_sync[0]}]
if {[get_collection_size $command_first] != 2} {error "Missing command heartbeats"}
set_false_path -to $command_first
set_net_delay -from [get_registers {*command_visibility*renew_toggle}] -to $command_first -max 5.0

# Fitting-only pixel setup margin. Sign-off clocks and uncertainties stay unchanged.
if {$quartus(nameofexecutable) eq "quartus_fit"} {
 set_clock_uncertainty -setup -from [get_clocks {clocks|pal_pll|altera_pll_i|cyclonev_pll|counter[0].output_counter|divclk}] -to [get_clocks {clocks|pal_pll|altera_pll_i|cyclonev_pll|counter[0].output_counter|divclk}] 1.500
}

set_false_path -to [get_registers {*ecs_choice_sync[0] *ecs_policy_sync[0]}]
set_net_delay -from [get_registers {*ecs_title_policy}] -to [get_registers {*ecs_policy_sync[0]}] -max 5.0

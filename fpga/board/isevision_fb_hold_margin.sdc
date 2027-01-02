# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
# See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

# Original external input delays remain unchanged in video.sdc.
# Overconstrain fitting to obtain route margin; sign off with an additional
# 0.100 ns guard on top of the original timing requirements at every corner.
set isevision_fb_hold_guard 0.100
if {$quartus(nameofexecutable) eq "quartus_fit"} {set isevision_fb_hold_guard 0.300}
set_clock_uncertainty -hold -enable_same_physical_edge -from [get_clocks c280] -to [get_clocks c280] $isevision_fb_hold_guard

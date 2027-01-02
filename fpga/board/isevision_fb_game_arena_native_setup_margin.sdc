# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
# See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

# Fitter-only setup guard for the high-rate pixel domain. Sign-off retains
# the original derived uncertainties and clock periods from video.sdc.
if {$quartus(nameofexecutable) eq "quartus_fit"} {
 set_clock_uncertainty -setup -from [get_clocks {clocks|pal_pll|altera_pll_i|cyclonev_pll|counter[0].output_counter|divclk}] -to [get_clocks {clocks|pal_pll|altera_pll_i|cyclonev_pll|counter[0].output_counter|divclk}] 1.200
}

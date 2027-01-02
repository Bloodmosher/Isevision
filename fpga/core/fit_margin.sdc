# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
# See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

# Additional universal-core fitting margin. Release analysis uses the original
# board constraints, including its existing 0.100 ns capture hold guard.
if {$quartus(nameofexecutable) eq "quartus_fit"} {
 set sample_cap_ports [remove_from_collection [get_ports {GPIO_1[*]}] [get_ports {GPIO_1[32]}]]
 set_input_delay -clock c280 -min 0.500 $sample_cap_ports
 set sample_pixel_clock [get_clocks {clocks|pal_pll|altera_pll_i|cyclonev_pll|counter[0].output_counter|divclk}]
 set_clock_uncertainty -setup -from $sample_pixel_clock -to $sample_pixel_clock 2.200
 # Reserve extra margin on the 100 MHz memory/FIFO-ready path as well.
 set sample_memory_clock [get_clocks {u0|pll|altera_pll_i|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}]
 set_clock_uncertainty -setup -from $sample_memory_clock -to $sample_memory_clock 0.400
}

# Fitter-only extra margin on the remaining one-cycle geometry subtraction.
# Final STA retains the normal pixel-clock requirement on this path.
if {$quartus(nameofexecutable) eq "quartus_fit"} {
 set_max_delay -from [get_registers {*woven_output*geometry*outh[*]}] -to [get_registers {*woven_output*geometry*top[*]}] 5.500
}

# Logo rebuild: keep extra fitter margin on output-mode fanout paths.
# These remain normal single-cycle paths in release timing analysis.
if {$quartus(nameofexecutable) eq "quartus_fit"} {
 set_max_delay -from [get_registers {output_mode_scaler}] -to [get_registers {*woven_output*scanout*xphase[*]}] 5.500
 set_max_delay -from [get_registers {flags_pix[4]}] -to [get_registers {*refresh_screen*v1}] 5.500
}

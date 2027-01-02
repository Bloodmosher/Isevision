# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
# See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

create_clock -name ref50 -period 20.000 [get_ports FPGA_CLK1_50]
# Worst-case standard Amiga C280 input (~28.64 MHz).
create_clock -name c280 -period 34.920 [get_ports {GPIO_1[32]}]
derive_pll_clocks
derive_clock_uncertainty
# Adaptive PLL initializes at 156 MHz: maximum allowed runtime rate.
set pal_clocks [get_clocks {*clocks*pal_pll*counter[0].output_counter*divclk}]
set half_clocks [get_clocks {*clocks*pal_pll*counter[1].output_counter*divclk}]


# External source timing is provisional until cable/level-shifter measurements.
# Assume data becomes valid within 12 ns after C280 rise and holds >= 1 ns.
set cap_ports [get_ports {GPIO_1[*]}]
set cap_ports [remove_from_collection $cap_ports [get_ports {GPIO_1[32]}]]
set_input_delay -clock c280 -max 12.0 $cap_ports
set_input_delay -clock c280 -min 1.0 $cap_ports
# Only first stages of explicit synchronizers are asynchronous endpoints.
foreach pattern {
 *clocks*clock_mux*pal_enable[0] *clocks*clock_mux*ntsc_enable[0] *arm_mem[0] *lock_cap[0] *arm_cap[0] *locks_ref[0]
 *ready_pix[0] *lock_pix[0] *bars_pix[0] *boot_control*ready_sync[0] *boot_control*bars_sync[0]
 *mode_mem[0] *hdmi_mem[0] *video_fault_mem[0] *published_ref[0] *selected_ref[0]
 *startup_splash*splash*visible_ref[0] *startup_splash*splash*done_pix[0] *startup_splash*splash*config_pix[0] *startup_splash*splash*logo_pix[0]
 *output_meter*frame_sync[0] *meter*hs[0] *meter*vs[0] *menu_button*button_sync[0]
 *hdmi_setup*irq_sync[0] *writer*scl_sync[0] *writer*sda_sync[0]
 *isevision_fb_frame*ready_sync[0] *isevision_fb_frame*hidden_sync[0]
 *isevision_fb_clear_cap_sync[0] *diag_clear_cap_sync[0] *diag_clear_mem_sync[0] *clock_monitor*clock_sync[0] *clock_monitor*vs_sync[0]
 *mailbox*req_seen[0] *mailbox*ack_seen[0]
 *bloom_enable_mem[0] *bloom_isevision_fb_mem[0]
} {
 set targets [get_registers -nowarn $pattern]
 if {[get_collection_size $targets] > 0} {set_false_path -to $targets}
}
# Bundled control payloads settle through two stages before the enable/toggle.
foreach pattern {*flags_cap_meta[*] *flags_pix_meta[*] *mailbox*req_meta[*] *mailbox*reply_meta[*]} {
 set targets [get_registers -nowarn $pattern]
 if {[get_collection_size $targets] > 0} {set_false_path -to $targets; set_net_delay -from [get_registers *] -to $targets -max 5.0}
}
# Reset-release chains synchronize asynchronous reset deassertion.
set_false_path -to [get_pins -compatibility_mode {*reset*stages[*]|clrn}]
# FIFO pointer CDC is constrained by the Intel dcfifo embedded SDC.
# Independently clocked line-buffer read/write ports are protected by mailbox ownership.
# Forwarded HDMI clock is inverted: data launches on pixel rising, samples half a cycle later.
set outports [get_ports {HDMI_TX_D[*] HDMI_TX_DE HDMI_TX_HS HDMI_TX_VS}]
foreach name {pal half} clocks [list $pal_clocks $half_clocks] {
 foreach_in_collection clk $clocks {
  create_generated_clock -name hdmi_$name -source [get_clock_info -targets $clk] -master_clock $clk -divide_by 1 -invert -add [get_ports HDMI_TX_CLK]
  set_output_delay -clock hdmi_$name -max 1.5 -add_delay $outports
  set_output_delay -clock hdmi_$name -min -0.5 -add_delay $outports
 }
}

set_clock_groups -logically_exclusive -group [add_to_collection $pal_clocks [get_clocks hdmi_pal]] -group [add_to_collection $half_clocks [get_clocks hdmi_half]]

# Slow open-drain control is clock-enabled at 100 kHz; no generated I2C clock.
set_false_path -to [get_ports {HDMI_I2C_SCL HDMI_I2C_SDA LED[*] HDMI_I2S HDMI_LRCLK HDMI_MCLK HDMI_SCLK}]

# Bound Gray-pointer propagation below the faster (10 ns) clock period.
# Embedded false paths handle metastability; net-delay bounds limit inter-bit arrival spread to less than one source cycle.
foreach {src dst} {
 {*fifo*|rdptr_g[*]} {*fifo*ws_dgrp*dffe18a*}
 {*fifo*|delayed_wrptr_g[*]} {*fifo*rs_dgwp*dffe15a*}
} {
 set sources [get_registers $src]
 set sinks [get_registers $dst]
 set_net_delay -from $sources -to $sinks -max 8.0
}

# FPGA Manager response bus is held through the four-phase handshake.
set_false_path -to [get_registers {*settings_link*gp_meta[*]}]

set targets [get_registers -nowarn {*trace_link*gp_meta[*]}]
if {[get_collection_size $targets] > 0} {set_false_path -to $targets}

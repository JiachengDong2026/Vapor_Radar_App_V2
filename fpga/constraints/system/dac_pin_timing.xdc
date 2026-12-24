# AD5791 Rev F, Table 4, 1.71..3.3 V IOVCC. Serial capture is FALLING SCLK.
# SCLK is a stopped FSM output, not a free-running divided clock. Relative
# pad timing is signed off by scripts/check_dac_pin_timing.tcl after route.
# Same-clock observation paths; the external contract uses routed pad delays.
set dac_pads [get_ports {dac_sclk[*] dac_sync_n[*] dac_sdin[*] dac_rst_n[*] dac_clr_n[*]}]
set dac_sys_clock [get_clocks -of_objects [get_pins u_clock/g_hw.u_mmcm/CLKOUT0]]
set dac_serial_clock [get_clocks -of_objects [get_pins u_clock/g_hw.u_serial_mmcm/CLKOUT0]]
set dac_phase_clock [get_clocks -of_objects [get_pins u_clock/g_hw.u_serial_mmcm/CLKOUT1]]
set dac_bank_site [get_sites -of_objects [get_package_pins K21]]
set dac_region [get_clock_regions -of_objects $dac_bank_site]
if {[llength $dac_region]!=1} {error "Unknown DAC clock region"}
set dac_pad_clock [get_clocks -of_objects [get_pins u_clock/g_hw.u_serial_mmcm/CLKOUT2]]
foreach driver {u_serial_pad u_serial_phase} {
    set_property USER_CLOCK_ROOT $dac_region [get_nets -of_objects [get_pins u_clock/g_hw.$driver/O]]
}
foreach {clk ports} [list $dac_sys_clock {dac_rst_n[*] dac_clr_n[*]} $dac_pad_clock {dac_sclk[*] dac_sdin[*]} $dac_phase_clock {dac_sync_n[*]}] {
    if {[llength $clk]!=1} {error "Missing AD5791 launch clock"}
    set_output_delay -clock $clk -max 0 [get_ports $ports]
    set_output_delay -clock $clk -min 0 [get_ports $ports]
}
# Only the three synchronizer inputs and stable bundled-word destination
# registers are asynchronous. Bound arrival before the third request stage.
source [file join [file dirname [info script]] dac_link_cdc.tcl]
# 5 pF DAC input is typical; 10 pF total is an explicit integration load budget.
# PCB differential flight/threshold/33-ohm series-R effect is checked separately
# with a 1.0 ns allowance; these are budgets, not extracted board measurements.
set_load 10.000 $dac_pads
set_property IOSTANDARD LVCMOS18 $dac_pads
set_property SLEW FAST [get_ports {dac_sclk[*] dac_sdin[*] dac_sync_n[*]}]
set_property DRIVE 12 [get_ports {dac_sync_n[*]}]

# Both channels use a three-stage toggle synchronizer. Data and mode are
# frozen until acceptance returns via a two-stage acknowledgement.
set dac_link_cells [get_cells -hier -regexp {.*\/link\/(captured_(half|word|mode)_reg\[[0-9]+\]|req_reg\[0\])}]
if {[llength $dac_link_cells]<4} {error "Missing DAC mailbox registers"}
set dac_ack [get_cells -hier -regexp {.*(finished_sys|taken_sys)_reg\[0\]}]
if {[llength $dac_ack]!=4} {error "Expected four DAC return synchronizers"}
set_max_delay -datapath_only 6.000 -from $dac_sys_clock -to $dac_link_cells
set_false_path -hold -from $dac_sys_clock -to $dac_link_cells
set_max_delay -datapath_only 6.000 -from $dac_serial_clock -to $dac_ack
set_false_path -hold -from $dac_serial_clock -to $dac_ack

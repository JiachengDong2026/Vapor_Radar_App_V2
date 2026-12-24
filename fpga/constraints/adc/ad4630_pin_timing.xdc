# Reusable AD4630 two-tick return (dual 50 MHz, legacy 25 MHz) timing contract, SYS=100 MHz.
# The multi-cycle constraints reflect the real SCK-fall to capture interval.
# Routed end-to-end signoff MUST also run check_ad4630_pin_timing.tcl.
# Input16ns is an implementation allocation, not a substituted ADC tDSDO:
# the checker measures actual outbound SCK/CS and inbound SDO delays.
set ad4630_sys [get_clocks -of_objects [get_pins -hier -filter {NAME =~ */cap_sck_reg/C}]]
set ad4630_outputs [get_ports {ADC_AD4630_SDI ADC_AD4630_RSTN ADC_AD4630_CNV ADC_AD4630_CSN ADC_AD4630_SCK}]
set_output_delay -clock $ad4630_sys -max 0.000 $ad4630_outputs
set_output_delay -clock $ad4630_sys -min 0.000 $ad4630_outputs
set_load 10.000 $ad4630_outputs
set_input_delay -clock $ad4630_sys -max 16.000 [get_ports {ADC_AD4630_SDO[*]}]
set_input_delay -clock $ad4630_sys -min 1.400 [get_ports {ADC_AD4630_SDO[*]}]
set ad4630_sample_regs [get_cells -hier -filter {NAME =~ */shift_word*_reg*}]
set ad4630_spi_regs [get_cells -hier -filter {NAME =~ */u_spi/read_data_reg*}]
set_multicycle_path 2 -setup -from [get_ports {ADC_AD4630_SDO[*]}] -to $ad4630_sample_regs
set_multicycle_path 1 -hold -from [get_ports {ADC_AD4630_SDO[*]}] -to $ad4630_sample_regs
set_multicycle_path 10 -setup -from [get_ports {ADC_AD4630_SDO[*]}] -to $ad4630_spi_regs
set_multicycle_path 9 -hold -from [get_ports {ADC_AD4630_SDO[*]}] -to $ad4630_spi_regs

# A second, fixed-clock capture engine is enabled only after both channels
# drain. Keep both sets of IO checks; only mismatched IO references are false.
set fast_pin [get_pins -hier -quiet -filter {NAME =~ */u_fast/sck_reg/C}]
if {[llength $fast_pin]} {
    # DAC occupies the adjacent CMT. Keep the replicated 25 MHz reference
    # on dedicated global clock tracks in the same vertical column.
    set_property CLOCK_DEDICATED_ROUTE SAME_CMT_COLUMN [get_nets -of_objects [get_pins u_clock/g_hw.u_ref25/O]]
    set adc_clk [get_clocks -of_objects $fast_pin]
    set fast_outputs [get_ports {ADC_AD4630_CNV ADC_AD4630_CSN ADC_AD4630_SCK}]
    set lanes [get_ports {ADC_AD4630_SDO[*]}]
    set_output_delay -clock $adc_clk -add_delay -max 0 $fast_outputs
    set_output_delay -clock $adc_clk -add_delay -min 0 $fast_outputs
    set_input_delay -clock $adc_clk -add_delay -max 16.000 $lanes
    set_input_delay -clock $adc_clk -add_delay -min 1.400 $lanes
    set fast_regs [get_cells -hier -filter {NAME =~ */u_fast/fast_shift*_reg*}]
    set_multicycle_path 2 -setup -from $lanes -to $fast_regs
    set_multicycle_path 1 -hold -from $lanes -to $fast_regs
    foreach src [list $adc_clk $ad4630_sys] dst [list $ad4630_sys $adc_clk] {
        set_false_path -from $src -through $lanes -to $dst
        set_false_path -from $src -through $fast_outputs -to $dst
    }
    # Frozen settings through request/active handshake; result words held
    # until the next conversion. The launch event is an independent toggle.
    set to_phy [get_cells -hier -regexp {.*\/u_fast\/((width|timeout)_latched_reg\[[0-9]+\]|run_sync_reg\[0\])}]
    set to_sys [get_cells -hier -regexp {.*\/u_fast\/((active|launch|result)_sync_reg\[0\]|words_reg\[[0-9]+\]|valid_reg|failed_reg)}]
    if {[llength $to_phy]!=26 || [llength $to_sys]!=53} {
        error "ADC mailbox endpoint count: [llength $to_phy]/[llength $to_sys]"
    }
    foreach src [list $ad4630_sys $adc_clk] dst [list $to_phy $to_sys] {
        set_max_delay -datapath_only 6.000 -from $src -to $dst
        set_false_path -hold -from $src -to $dst
    }
}

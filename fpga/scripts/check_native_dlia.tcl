# Standalone synthesis check for the production full-rate channel (no BIT).
set root [file normalize [file join [file dirname [info script]] ..]]
set rtl [file join $root rtl]
read_verilog [glob $rtl/dila/*.v]
synth_design -include_dirs [list $rtl/include $rtl/dila] -mode out_of_context -part xcku11p-ffva1156-2-i -top dila_core \
    -generic USE_CAPTURE_TAGS=1 -generic NATIVE_SUPPORTED=1 -generic MAX_POINTS=20480
create_clock -name sys_clk -period 10 [get_ports sys_clk]
report_utilization -hierarchical -file native_utilization.rpt
report_timing_summary -file native_timing.rpt
if {[llength [get_cells -hier -filter {REF_NAME =~ URAM*}]] < 10} {
    error "Native DLIA RAMs not mapped to UltraRAM"
}
puts "DLIA_NATIVE_SYNTH_PASS"

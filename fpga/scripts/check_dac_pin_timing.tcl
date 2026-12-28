# Source only after route of the 246 MHz dual-edge SYNC AD5791 RTL and dac_pin_timing.xdc.
# Clock-to-pad bounds include register clock insertion, C->Q, routing and OBUF.
# Fast/min vs Slow/max subtraction is deliberately conservative across PVT;
# no common-clock pessimism credit is taken. No false paths are introduced.
set dac_check_root [file normalize [file join [file dirname [info script]] ..]]
if {![info exists dac_check_out]} {set dac_check_out "$dac_check_root/reports/dac_pin_timing"}
file mkdir $dac_check_out
set dac_check_report [open "$dac_check_out/pad_timing.txt" w]
set dac_check_failures 0
set dac_check_worst 1.0e9
set dac_period [expr {1000.0/246}]
set dac_high_ticks 5
set dac_low_ticks 5
set dac_board_skew 1.0
# Retain the previous edge budget and check it against routed uncertainty.
# Increasing this deduction tightens every datasheet interval check.
set dac_edge_uncertainty 0.550
set dac_frequency_ppm 100.0
set dac_tick_min [expr {$dac_period/(1.0+$dac_frequency_ppm/1000000.0)}]
puts $dac_check_report "AD5791 Rev F, 1.71..3.3 V; falling-edge capture; period=10 ticks, minimum high/low=5/5 ticks; first fall=2, final hold=1.2"
puts $dac_check_report "SYS=100MHz DAC=246MHz SYNC=0deg/20% duty, clock tolerance=100ppm, edge interval uncertainty=0.550ns, PCB differential=1.000ns, load>=10pF"
puts $dac_check_report "All bounds are ns. Board load/skew/tolerance are explicit integration budgets, not PCB measurements."
proc dac_bound {port transition delay_type} {
    global dac_check_report dac_edge_uncertainty
    set pobj [get_ports -quiet $port]
    if {[llength $pobj]!=1} {error "Missing DAC pad $port"}
    if {[get_property LOAD $pobj]<10.0} {error "DAC pad $port load is below the 10pF qualification budget"}
    if {[get_property IOSTANDARD $pobj]!="LVCMOS18"} {error "DAC pad $port must use LVCMOS18"}
    set serial [regexp {^dac_(sdin|sclk|sync_n)} $port]
    set paths [get_timing_paths -delay_type $delay_type -${transition}_to $pobj -max_paths 16 -nworst 16]
    if {![llength $paths] || [llength $paths]>=16} {error "Missing or truncated $transition/$delay_type paths to $port"}
    set sync [string match dac_sync_n* $port]
    set edges {}
    set values {}
    foreach path $paths {
        if {[get_property EXCEPTION $path]!=""} {error "DAC pad $port still has an overriding timing exception; remove DAC from slow-GPIO/datapath-only rules"}
        if {[get_property OUTPUT_DELAY $path]!=0} {error "DAC observation output delay must be zero for $port"}
        set cp [get_property STARTPOINT_CLOCK $path]
        set expected [expr {$serial ? 1000.0/246 : 10.0}]
        if {abs([get_property PERIOD $cp]-$expected)>0.001} {error "Unexpected DAC launch clock on $port"}
        set start [get_property STARTPOINT_PIN $path]
        set cell [get_cells -of_objects $start]
        set phase [get_property STARTPOINT_CLOCK_EDGE $path]
        if {$sync} {
            if {[get_property REF_NAME $cell] ne "OSERDESE3" || [get_property REF_PIN_NAME $start] ne "CLK"} {error "Expected ODDRE1 SYNC output $port"}
            if {abs($phase)<0.002} {
                lappend edges first
            } elseif {abs($phase-0.2*$expected)<0.002} {
                lappend edges second
            } else {error "Unexpected SYNC launch phase $phase at $port"}
        } else {
            if {![string match FD* [get_property REF_NAME $cell]] || [get_property REF_PIN_NAME $start]!="C"} {error "Expected registered DAC output $port"}
            if {abs($phase)>0.002} {error "Unexpected WAVEFORM phase $phase at $port"}
        }
        set output_pins [get_pins -of_objects $cell -filter {DIRECTION == OUT}]
        foreach net [concat [get_nets -of_objects $output_pins] [get_nets -of_objects $pobj]] {
            set route_state [get_property ROUTE_STATUS $net]
            if {$route_state ni {ROUTED INTRASITE}} {error "DAC pad $port has an unrouted output path: $net status=$route_state"}
        }
        if {[get_property UNCERTAINTY $path]>$dac_edge_uncertainty+0.0001} {error "Observed uncertainty exceeds declared 0.550ns edge budget at $port"}
        # Bound C-to-pad delay across BOTH arcs. The RTL launch offsets are
        # included once below, scaled with the fastest allowed reference.
        set arrival [expr {[get_property ARRIVAL_TIME $path]-$phase}]
        puts $dac_check_report "$port $transition $delay_type phase=$phase arrival=$arrival corner=[get_property CORNER $path] start=$start clock_delay=[get_property STARTPOINT_CLOCK_DELAY $path] datapath=[get_property DATAPATH_DELAY $path]"
        lappend values $arrival
    }
    if {$sync && [lsort -unique $edges] ne {first second}} {error "Missing SYNC launch edge for $port $transition/$delay_type"}
    set ordered [lsort -real $values]
    return [lindex $ordered [expr {$delay_type eq "max" ? "end" : 0}]]
}
proc dac_requirement {ch name available required} {
    global dac_check_report dac_check_failures dac_check_worst
    set slack [expr {$available-$required}]
    puts $dac_check_report [format "CH%d %-29s available=%9.3f required=%7.3f margin=%9.3f %s" $ch $name $available $required $slack [expr {$slack>=0?"PASS":"FAIL"}]]
    if {$slack<$dac_check_worst} {set dac_check_worst $slack}
    if {$slack<0} {incr dac_check_failures}
}
foreach ch {0 1} {
    foreach signal {sclk sync_n sdin rst_n clr_n} {
        set port [format {dac_%s[%d]} $signal $ch]
        foreach transition {rise fall} {
            set early($signal,$transition) [dac_bound $port $transition min]
            set late($signal,$transition) [dac_bound $port $transition max]
        }
    }
    # 246 MHz: first falling edge two ticks after SYNC,
    # 23*10 intervals, last hold 1.2 ticks, then 12.8 ticks high.
    set high [expr {$dac_high_ticks*$dac_tick_min}]
    set low [expr {$dac_low_ticks*$dac_tick_min}]
    set first [expr {2*$dac_tick_min}]
    set sync_high [expr {12.8*$dac_tick_min}]
    set e $dac_edge_uncertainty
    set b $dac_board_skew
    # Same clock phase, FD and pad on consecutive falling edges; no inter-pad skew.
    dac_requirement $ch t1_sclk_period [expr {10*$dac_tick_min-$e}] 40
    dac_requirement $ch t2_sclk_high [expr {$high+$early(sclk,fall)-$late(sclk,rise)-$b-$e}] 15
    dac_requirement $ch t3_sclk_low [expr {$low+$early(sclk,rise)-$late(sclk,fall)-$b-$e}] 9
    set data_latest [expr {max($late(sdin,rise),$late(sdin,fall))}]
    set data_earliest [expr {min($early(sdin,rise),$early(sdin,fall))}]
    dac_requirement $ch t8_sdin_setup [expr {$high+$early(sclk,fall)-$data_latest-$b-$e}] 9
    dac_requirement $ch t9_sdin_hold [expr {$low+$data_earliest-$late(sclk,fall)-$b-$e}] 12
    dac_requirement $ch t4_sync_setup [expr {$first+$early(sclk,fall)-$late(sync_n,fall)-$b-$e}] 5
    dac_requirement $ch t5_sync_last_fall_hold [expr {1.2*$dac_tick_min+$early(sync_n,rise)-$late(sclk,fall)-$b-$e}] 2
    dac_requirement $ch t6_sync_high [expr {$sync_high+$early(sync_n,fall)-$late(sync_n,rise)-$b-$e}] 48
    dac_requirement $ch t7_sync_high_to_next_fall [expr {$sync_high+$first+$early(sclk,fall)-$late(sync_n,rise)-$b-$e}] 8
    dac_requirement $ch t17_sync_fall_to_first_rise [expr {$first+$low+$early(sclk,rise)-$late(sync_n,fall)-$b-$e}] 0
    dac_requirement $ch t20_sync_high_to_next_rise [expr {3.8*$dac_tick_min+$early(sclk,rise)-$late(sync_n,rise)-$b-$e}] 0
    dac_requirement $ch t15_clear_low [expr {100.0/1.0001+$early(clr_n,rise)-$late(clr_n,fall)-$b-$e}] 50
    # t21 is 35ns TYPICAL in Table 4, not a guaranteed minimum. Retain the
    # project's 1.01us reset pulse as engineering evidence, not a false limit.
    puts $dac_check_report [format "CH%d RESET low conservative bound %.3f ns; datasheet t21=35ns TYP, not a specified min" $ch [expr {1010.0/1.0001+$early(rst_n,rise)-$late(rst_n,fall)-$b-$e}]]
}
puts $dac_check_report "LDAC is statically tied low; pulsed-LDAC t10/t11/t12 not applicable. SDO readback is not implemented."
puts $dac_check_report [format "Overall minimum margin=%.3f ns; failing checks=%d" $dac_check_worst $dac_check_failures]
close $dac_check_report
if {$dac_check_failures} {error "DAC_PIN_TIMING_FAIL checks=$dac_check_failures; see $dac_check_out/pad_timing.txt"}
puts [format "DAC_PIN_TIMING_PASS max_SPI=24600000Hz minimum_margin=%.3fns PCB_skew=1ns edge_budget=0.550ns tolerance=100ppm" $dac_check_worst]

# Independent ADC 1.2 structural audit, in addition to report_cdc and pad timing.
# Vivado's default CDC report omits timed mailboxes for this clock pair.
set_param general.maxThreads 2
open_checkpoint [file normalize [lindex $argv 0]]
set dir [file normalize [lindex $argv 1]]
set log [open "$dir/adc_review.tsv" w]
set base u_member1/g_dual.u_adc_dual
set fast $base/u_fast
proc require_one {objects name} {
    if {[llength $objects]!=1} {error "Expected one $name, got $objects"}
    return [lindex $objects 0]
}
proc check_sync {chain count clk driver reset} {
    global log
    for {set bit 0} {$bit<$count} {incr bit} {
        set ff [format {%s_reg[%d]} $chain $bit]
        set cell [require_one [get_cells -quiet $ff] $ff]
        if {![get_property ASYNC_REG $cell] || [get_clocks -of_objects [get_pins $ff/C]] ne $clk} {error "Bad synchronizer $ff"}
        set pin [expr {$bit==0 && $reset ? "CLR" : "D"}]
        set net [get_nets -of_objects [get_pins $ff/$pin]]
        set source [get_pins -leaf -of_objects $net -filter {DIRECTION == OUT}]
        if {[get_property NAME [require_one $source driver]] ne "$driver/Q"} {error "Unexpected $ff/$pin driver: $source"}
        if {$bit} {
            foreach kind {min max} {
                set path [require_one [get_timing_paths -from [get_pins $driver/C] -to [get_pins $ff/D] -delay_type $kind -max_paths 1] $ff]
                if {[get_property SLACK $path]<0 || [get_property EXCEPTION $path] ne ""} {error "Bad sync stage $ff"}
                puts $log "SYNC\t$ff\t$kind\t[get_property SLACK $path]"
            }
        }
        set driver $ff
    }
}
set ac g_hw.adc_raw
set sc sys_raw
check_sync $fast/release_pipe 3 $ac $fast/fast_reset_n_reg 1
check_sync $fast/run_sync 3 $ac $fast/request_reg 0
set expected [dict create ${fast}/run_sync_reg\[0\]/D $fast/request_reg/C]
foreach {sig driver} {active active launch launch_toggle result result_toggle} {
    check_sync $fast/${sig}_sync 2 $sc $fast/${driver}_reg 0
    dict set expected ${fast}/${sig}_sync_reg\[0\]/D $fast/${driver}_reg/C
}
foreach {dst src size} {width cnv_ticks 5 timeout busy_timeout 20} {
    for {set i 0} {$i<$size} {incr i} {
        dict set expected $fast/${dst}_latched_reg\[$i\]/D $base/u_regs0/${src}_reg\[$i\]/C
    }
}
for {set i 0} {$i<48} {incr i} {
    dict set expected $fast/words_reg\[$i\]/D $fast/result_reg\[$i\]/C
}
foreach dst {valid failed} {dict set expected $fast/${dst}_reg/D $fast/result_reg\[48\]/C}
set min_slack 999
foreach a [list $sc $ac] b [list $ac $sc] {
    set paths [get_timing_paths -from [get_clocks $a] -to [get_clocks $b] -max_paths 200 -delay_type max]
    foreach path $paths {
        set src [get_property STARTPOINT_PIN $path];set dst [get_property ENDPOINT_PIN $path]
        if {![dict exists $expected $dst] || [dict get $expected $dst] ne $src} {error "Unexpected path $src to $dst"}
        dict unset expected $dst
        set slack [get_property SLACK $path]
        if {$slack<0 || [get_property EXCEPTION $path] ne "MaxDelay Path 6.000ns -datapath_only"} {error "ADC timing $dst"}
        set min_slack [expr {min($slack,$min_slack)}]
        set ff [file dirname $dst]
        set fanin [all_fanin -flat -startpoints_only -to [get_pins [list $ff/D $ff/CE]]]
        if {$src ni $fanin} {error "Lost source $dst"}
        if {![string match {*_sync_reg*} $dst]} {
            if {$b eq $sc} {
                if {"$fast/result_sync_reg\[1\]/C" ni $fanin || "$fast/result_seen_reg/C" ni $fanin} {error "Ungated result $dst"}
            } elseif {"$fast/run_sync_reg\[2\]/C" ni $fanin || "$fast/active_reg/C" ni $fanin} {error "Ungated settings $dst"}
            foreach pin $fanin {
                if {$pin ne $src && [get_clocks -of_objects $pin] ne $b} {error "Extra asynchronous input $pin to $dst"}
            }
        }
        puts $log "$src\t$dst\t$slack\t$fanin"
    }
}
if {[dict size $expected]} {error "Missing ADC paths: $expected"}
foreach prefix [list $base $fast] {
    set meta $prefix/busy_meta_reg;set sync $prefix/busy_sync_reg
    foreach ff [list $meta $sync] {
        if {![get_property ASYNC_REG [get_cells $ff]]} {error "Bad BUSY $ff"}
    }
    if {[all_fanin -flat -startpoints_only -to [get_pins $meta/D]] ne "ADC_AD4630_BUSY"} {error "Missing BUSY input"}
    foreach kind {min max} {
        set path [require_one [get_timing_paths -from [get_pins $meta/C] -to [get_pins $sync/D] -delay_type $kind] $sync]
        if {[get_property SLACK $path]<0 || [get_property EXCEPTION $path] ne ""} {error "Bad BUSY stage $sync"}
    }
}
close $log
puts "ADC_STRUCTURAL_REVIEW_PASS paths=79 worst_slack=$min_slack"
exit

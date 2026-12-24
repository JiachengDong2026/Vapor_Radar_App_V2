# vivado -mode batch -source review_dac_netlist.tcl -tclargs routed.dcp cdc_review
set dir [file normalize [lindex $argv 1]]
set_param general.maxThreads 2
open_checkpoint [file normalize [lindex $argv 0]]
source $dir/dac_expected.tcl
set log [open $dir/dac_review.tsv w]
proc one {objects msg} {
    if {[llength $objects]!=1} {error "Expected one $msg: $objects"}
    return [lindex $objects 0]
}
proc checkbit {pin clock} {
    set cell [one [get_cells -of_objects $pin] $pin]
    if {![string match FD* [get_property REF_NAME $cell]] || [get_property NAME [one [get_clocks -of_objects [get_pins $cell/C]] $cell]] ne $clock} {error "Unexpected flop/clock $pin ($clock)"}
    return $cell
}
proc direct {source target} {
    set net [one [get_nets -of_objects $target] $target]
    set drivers [get_property NAME [get_pins -leaf -of_objects $net -filter {DIRECTION == OUT}]]
    if {[llength $drivers]!=1 || [lindex $drivers 0] ne "$source/Q"} {error "Expected $source/Q to $target, got $drivers"}
}
if {[llength $dac_entries]!=122} {error "Incomplete DAC inventory"}
set worst 999
foreach entry $dac_entries {
    lassign $entry ch rule start dest src_clk dst_clk depth
    set s [one [get_pins -quiet $start] $start];set d [one [get_pins -quiet $dest] $dest]
    set source [checkbit $s $src_clk];set target [checkbit $d $dst_clk]
    if {$rule!=17} {direct $source $d}
    if {$rule!=9} {
        set path [one [get_timing_paths -from $s -to $d -delay_type max -max_paths 1] $dest]
        set req [get_property REQUIREMENT $path];set slack [get_property SLACK $path];set exc [get_property EXCEPTION $path]
        puts $log "$start\t$dest\t$req\t$slack\t$exc";flush $log
        if {$req!=6.0 || $slack<0 || ![string match -nocase {*max*delay*} $exc]} {error "Unbounded or failing DAC path $dest: req=$req,slack=$slack,exc=$exc"}
        set worst [expr {min($slack,$worst)}]
    }
    if {$rule==17} {
        set ce [one [get_pins $target/CE] $target]
        set ce_launch [lsort -unique [concat [get_property NAME [all_fanin -flat -startpoints_only -to $ce]] [get_property NAME [all_fanin -flat -startpoints_only -to $d]]]]
        puts $log "FANIN $ce_launch";flush $log
        if {$start ni $ce_launch} {error "Missing payload $start"}
        set base [file dirname $target]
        foreach ff {{req_reg[2]} captured_reg} {if {"$base/$ff/C" ni $ce_launch} {error "Unexpected enable $ce: $ce_launch"}}
        foreach name $ce_launch {if {$name ni [list $start "$target/C" "$base/req_reg\[2\]/C" "$base/captured_reg/C" "$base/release_pipe_reg\[2\]/C"]} {error "Unknown enable launch $name"}}
    } else {
        set first [string range $target 0 end-3]
        for {set i 0} {$i<$depth} {incr i} {
            set stage [format {%s[%d]} $first $i];set cell [one [get_cells -quiet $stage] $stage]
            if {![get_property ASYNC_REG $cell]} {error "Not a synchronizer: $cell"}
            checkbit [get_pins $cell/C] $dst_clk
            if {$i} {
                direct $prev [get_pins $cell/D]
                foreach type {min max} {
                    set p [one [get_timing_paths -from [get_pins $prev/C] -to [get_pins $cell/D] -delay_type $type -max_paths 1] $cell]
                    if {[get_property SLACK $p]<0 || [get_property EXCEPTION $p] ne ""} {error "Failed stage $cell"}
                    puts $log "SYNC\t$cell\t$type\t[get_property SLACK $p]"
                }
            }
            set prev $cell
        }
    }
}
close $log
puts "DAC_STRUCTURAL_REVIEW_PASS paths=[llength $dac_entries] worst_slack=$worst"
exit

# SRAM only. Identity checks are intentionally performed before programming.
proc report_progress {message} {
    puts $message
    flush stdout
}

set code [catch {
    if {[llength $argv]!=2} {error "Expected BIT and JTAG serial"}
    set bit [file normalize [lindex $argv 0]]
    set serial [lindex $argv 1]
    if {![file isfile $bit]} {error "BIT missing"}
    report_progress "PROGRAM_STAGE CONNECT"
    open_hw_manager
    connect_hw_server -url localhost:3121 -allow_non_jtag
    set matches {}
    foreach target [get_hw_targets] {
        if {[file tail $target] eq $serial} {lappend matches $target}
    }
    if {[llength $matches]!=1} {error "Expected one cable serial $serial, found: [get_hw_targets]"}
    set target [lindex $matches 0]
    current_hw_target $target
    set tck_hz 3000000
    set_property PARAM.FREQUENCY $tck_hz $target
    open_hw_target $target
    set actual_tck_hz [get_property PARAM.FREQUENCY $target]
    report_progress "JTAG_TCK_HZ=$actual_tck_hz"
    if {$actual_tck_hz ne $tck_hz} {error "Expected JTAG TCK $tck_hz Hz, got $actual_tck_hz Hz"}
    set devices [get_hw_devices]
    if {[llength $devices]!=1} {error "Unexpected JTAG chain: $devices"}
    set dev [lindex $devices 0]
    puts "DEVICE_PART=[get_property PART $dev] IDCODE=[get_property IDCODE_HEX $dev]"
    if {[get_property PART $dev] ne "xcku11p" || [get_property IDCODE_HEX $dev] ne "04A4E093"} {
        error "Board identity mismatch"
    }
    current_hw_device $dev
    set_property PROGRAM.FILE $bit $dev
    report_progress "PROGRAM_STAGE TRANSFER"
    program_hw_devices $dev
    set checks {
        {REGISTER.CONFIG_STATUS.BIT[00]_CRC_ERROR} 0
        {REGISTER.CONFIG_STATUS.BIT[04]_END_OF_STARTUP_(EOS)_STATUS} 1
        {REGISTER.CONFIG_STATUS.BIT[13]_DONE_INTERNAL_SIGNAL_STATUS} 1
        {REGISTER.CONFIG_STATUS.BIT[14]_DONE_PIN} 1
        {REGISTER.CONFIG_STATUS.BIT[15]_IDCODE_ERROR} 0
        {REGISTER.CONFIG_STATUS.BIT[16]_SECURITY_ERROR} 0
        {REGISTER.CONFIG_STATUS.BIT[29]_BAD_PACKET_ERROR} 0
    }
    report_progress "PROGRAM_STAGE VERIFY [expr {[llength $checks] / 2}]"
    refresh_hw_device -update_hw_probes false $dev
    set passed 0
    foreach {property expected} $checks {
        set actual [get_property $property $dev]
        puts "CONFIG $property=$actual EXPECTED=$expected"
        if {$actual ne $expected} {error "Configuration failed: $property"}
        report_progress "PROGRAM_VERIFY_OK [incr passed]"
    }
    report_progress "FPGA_JTAG_SRAM_PROGRAM_PASS"
} message]
catch {close_hw_target}
catch {disconnect_hw_server}
catch {close_hw_manager}
if {$code} {
    puts stderr "FPGA_JTAG_SRAM_PROGRAM_FAIL: $message"
    exit 1
}
exit 0

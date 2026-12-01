# Static timing analysis of DC mapped NPU netlist.
source [file join [file dirname [file normalize [info script]]] setup_pt.tcl]
read_verilog $NETLIST
current_design $TOP
link_design $TOP
read_sdc $SDC
redirect -file [file join $REPORT_DIR check_timing.rpt] {check_timing -verbose}
redirect -file [file join $REPORT_DIR clocks.rpt] {report_clock}
update_timing
redirect -file [file join $REPORT_DIR timing_setup.rpt] {
    report_timing -delay_type max -max_paths 30 -path_type full
}
redirect -file [file join $REPORT_DIR timing_hold.rpt] {
    report_timing -delay_type min -max_paths 30 -path_type full
}
redirect -file [file join $REPORT_DIR constraint_violators.rpt] {
    report_constraint -all_violators
}
puts "NPU STA reports: $REPORT_DIR"
exit

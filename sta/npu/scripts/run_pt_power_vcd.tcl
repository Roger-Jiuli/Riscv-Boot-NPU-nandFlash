# PrimePower RTL-VCD annotated average-power analysis.
# Run from PROJECT_ROOT/sta/npu/scripts:
#   export NPU_VCD=../../activity/...  # prefer absolute path instead
#   pt_shell -f run_pt_power_vcd.tcl 2>&1 | tee ../run_pt_power_vcd.log
source [file join [file dirname [file normalize [info script]]] setup_pt.tcl]
set_app_var power_enable_analysis true
set_app_var power_analysis_mode averaged

if {![info exists ::env(NPU_VCD)] || $::env(NPU_VCD) eq ""} {
    error "Set environment variable NPU_VCD to an existing RTL VCD path"
}
set ACTIVITY [file normalize $::env(NPU_VCD)]
if {![file exists $ACTIVITY]} {error "VCD file not found: $ACTIVITY"}
set tag [file rootname [file tail $ACTIVITY]]
puts "Reading RTL VCD: $ACTIVITY"

read_verilog $NETLIST
current_design $TOP
link_design $TOP
read_sdc $SDC
redirect -file [file join $REPORT_DIR ${tag}_check_timing.rpt] {check_timing -verbose}
update_timing

# Strip simulation's tb_npu_top/dut prefix, map RTL objects to synthesized NPU.
read_vcd -rtl -strip_path tb_npu_top/dut $ACTIVITY
redirect -file [file join $REPORT_DIR ${tag}_activity.rpt] {report_switching_activity}
update_power
redirect -file [file join $REPORT_DIR ${tag}_power_summary.rpt] {report_power}
redirect -file [file join $REPORT_DIR ${tag}_power_hierarchy.rpt] {report_power -hierarchy}
puts "Generated activity and power reports under $REPORT_DIR, tag=$tag"
exit

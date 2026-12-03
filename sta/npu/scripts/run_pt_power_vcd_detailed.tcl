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
# Print actual design/report units; do not infer units from report numbers.
redirect -file [file join $REPORT_DIR ${tag}_units.rpt] {report_units}
redirect -file [file join $REPORT_DIR ${tag}_check_timing.rpt] {check_timing -verbose}
update_timing

# Strip simulation's tb_npu_top/dut prefix, map RTL objects to synthesized NPU.
read_vcd -rtl -strip_path tb_npu_top/dut $ACTIVITY
redirect -file [file join $REPORT_DIR ${tag}_activity_before.rpt] {report_switching_activity}
update_power
redirect -file [file join $REPORT_DIR ${tag}_activity_after.rpt] {report_switching_activity}
redirect -file [file join $REPORT_DIR ${tag}_power_summary.rpt] {report_power}
redirect -file [file join $REPORT_DIR ${tag}_power_hierarchy.rpt] {report_power -hierarchy}

# Hotspot localization: total-power hierarchy, per-cell and per-net breakdown.
redirect -file [file join $REPORT_DIR ${tag}_power_hierarchy_levels3.rpt] {report_power -hierarchy -levels 3}
redirect -file [file join $REPORT_DIR ${tag}_cell_dynamic_top100.rpt] {report_power -cell_power -sort_by dynamic_power -nworst 100}
redirect -file [file join $REPORT_DIR ${tag}_cell_internal_top100.rpt] {report_power -cell_power -sort_by cell_internal_power -nworst 100}
redirect -file [file join $REPORT_DIR ${tag}_cell_leakage_top100.rpt] {report_power -cell_power -sort_by cell_leakage_power -nworst 100}
redirect -file [file join $REPORT_DIR ${tag}_net_switching_top100.rpt] {report_power -net_power -sort_by net_switching_power -nworst 100}

# PE array scoped analysis. This changes only reporting scope, not power calculation.
current_instance u_pe_array
redirect -file [file join $REPORT_DIR ${tag}_pe_cell_dynamic_top100.rpt] {report_power -cell_power -sort_by dynamic_power -nworst 100}
redirect -file [file join $REPORT_DIR ${tag}_pe_cell_internal_top100.rpt] {report_power -cell_power -sort_by cell_internal_power -nworst 100}
redirect -file [file join $REPORT_DIR ${tag}_pe_net_switching_top100.rpt] {report_power -net_power -sort_by net_switching_power -nworst 100}
current_instance /
puts "Generated summary, hierarchy, cell/net hotspots, PE hotspots, units and activity reports under $REPORT_DIR, tag=$tag"
exit

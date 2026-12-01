# Pre-layout V8 gate-level power baseline (PrimePower).
# Run from sta/npu/scripts (or any directory); without SAIF/VCD, dynamic power
# depends on inferred/default activity and is NOT workload-specific.
source [file join [file dirname [file normalize [info script]]] setup_pt.tcl]
set_app_var power_enable_analysis true
set_app_var power_analysis_mode averaged
read_verilog $NETLIST
current_design $TOP
link_design $TOP
read_sdc $SDC
redirect -file [file join $REPORT_DIR check_timing_power.rpt] {check_timing -verbose}
update_timing

# Optional switching activity. Configure BOTH variables in the shell:
# export NPU_SAIF=/absolute/path/to/npu.saif
# export NPU_SAIF_INSTANCE=tb_npu_top/dut
# The instance must match the simulation hierarchy used to write SAIF.
if {[info exists ::env(NPU_SAIF)] && $::env(NPU_SAIF) ne ""} {
    set ACTIVITY [file normalize $::env(NPU_SAIF)]
    if {![file exists $ACTIVITY]} {error "SAIF not found: $ACTIVITY"}
    if {![info exists ::env(NPU_SAIF_INSTANCE)] || $::env(NPU_SAIF_INSTANCE) eq ""} {
        error "NPU_SAIF_INSTANCE required when NPU_SAIF is set"
    }
    puts "Reading SAIF: $ACTIVITY for $::env(NPU_SAIF_INSTANCE)"
    read_saif -input $ACTIVITY -instance_name $::env(NPU_SAIF_INSTANCE)
} else {
    puts "WARNING: no NPU_SAIF provided; this is a default-activity power estimate."
}
update_power
redirect -file [file join $REPORT_DIR power_summary.rpt] {report_power}
redirect -file [file join $REPORT_DIR power_hierarchy.rpt] {report_power -hierarchy}
puts "NPU power reports: $REPORT_DIR"
exit

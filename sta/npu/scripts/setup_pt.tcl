# NPU V8 PrimeTime / PrimePower setup
# Layout: <PROJECT>/sta/npu/scripts and <PROJECT>/syn/npu/outputs/100m
# Resolve paths from the script location, independent of current working directory.
set TOP npu_top
set SCRIPT_DIR [file dirname [file normalize [info script]]]
set STA_DIR [file dirname $SCRIPT_DIR]
set PROJECT_ROOT [file dirname [file dirname $STA_DIR]]
set SYN_DIR [file join $PROJECT_ROOT syn npu]
set REPORT_DIR [file join $STA_DIR reports]
set WORK_DIR [file join $STA_DIR work]
set NETLIST [file join $SYN_DIR outputs 100m npu_top_netlist.v]
set SDC [file join $SYN_DIR outputs 100m npu_top.sdc]

if {[info exists ::env(SMIC13_LIB_DIR)] && $::env(SMIC13_LIB_DIR) ne ""} {
    set LIB_DIR $::env(SMIC13_LIB_DIR)
} else {
    set LIB_DIR "/home/design/pdk/smic13/STD/Synopsys"
}
set LIB [file join $LIB_DIR smic13_tt.db]
foreach path [list $NETLIST $SDC $LIB] {
    if {![file exists $path]} {error "Required file not found: $path"}
}
file mkdir $REPORT_DIR
file mkdir $WORK_DIR
set_app_var search_path [concat $search_path [list $SYN_DIR $LIB_DIR]]
set_app_var link_path [list "*" $LIB]
puts "NPU PrimeTime: PROJECT_ROOT=$PROJECT_ROOT"
puts "NPU PrimeTime: TOP=$TOP"
puts "NPU PrimeTime: NETLIST=$NETLIST"
puts "NPU PrimeTime: SDC=$SDC"
puts "NPU PrimeTime: LIB=$LIB"
puts "NPU PrimeTime: REPORT_DIR=$REPORT_DIR"

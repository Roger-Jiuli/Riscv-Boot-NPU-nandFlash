# V9-P2 PrimeTime STA
# Run from any directory with pt_shell -f run_pt_v9p2_sta.tcl.
# Requires the existing setup_pt.tcl in the same directory.

set SCRIPT_DIR [file dirname [file normalize [info script]]]
source [file join $SCRIPT_DIR setup_pt.tcl]

set REPORT_DIR [file join $STA_DIR reports v9p2_sta]
file mkdir $REPORT_DIR

proc write_report {path body} {
    # Execute the report body in the caller's scope so it can access
    # collections such as gate_latch_d_pins and psum_d_pins.
    uplevel 1 [list redirect -file $path $body]
}

proc count_collection {label collection} {
    set n [sizeof_collection $collection]
    puts [format "%-34s %d" $label $n]
    return $n
}

# ----------------------------------------------------------------------
# 1. Read the V9-P2 gate-level netlist and the existing 100 MHz SDC.
# ----------------------------------------------------------------------
read_verilog $NETLIST
current_design $TOP
link_design $TOP
read_sdc $SDC
update_timing

# ----------------------------------------------------------------------
# 2. Inventory all sequential cells recognized by PrimeTime.
# ----------------------------------------------------------------------
set all_seq_cells [all_registers -cells]
set all_ff_cells  [all_registers -edge_triggered -cells]
set all_latch_cells [all_registers -level_sensitive -cells]

set all_ff_d_pins [all_registers -edge_triggered -data_pins]
set all_ff_ck_pins [all_registers -edge_triggered -clock_pins]
set all_latch_d_pins [all_registers -level_sensitive -data_pins]

set f [open [file join $REPORT_DIR 01_sequential_inventory.rpt] w]
puts $f "PrimeTime sequential-cell inventory"
puts $f "TOP = $TOP"
puts $f "NETLIST = $NETLIST"
puts $f "SDC = $SDC"
puts $f ""
puts $f "All sequential cells: [sizeof_collection $all_seq_cells]"
puts $f "Edge-triggered registers: [sizeof_collection $all_ff_cells]"
puts $f "Level-sensitive latches: [sizeof_collection $all_latch_cells]"
puts $f "FF data pins: [sizeof_collection $all_ff_d_pins]"
puts $f "FF clock pins: [sizeof_collection $all_ff_ck_pins]"
puts $f "Latch data pins: [sizeof_collection $all_latch_d_pins]"
close $f

# Clock coverage is checked with check_timing and report_analysis_coverage.
# PrimeTime O-2018.06 does not accept get_clocks -of_objects.

# ----------------------------------------------------------------------
# 3. Identify the PSUM registers and their four gated-clock nets.
#    Names are taken from the actual V9-P2 DC netlist:
#      psum_reg_* / CK
#      psum_bank_clk[0:3]
# ----------------------------------------------------------------------
set psum_ff_cells [get_cells -hierarchical -quiet *psum_reg_*]
set psum_d_pins [get_pins -hierarchical -quiet *psum_reg_*/D]
set psum_ck_pins [get_pins -hierarchical -quiet *psum_reg_*/CK]

set gate_latch_cells [get_cells -hierarchical -quiet *u_clock_gate_enable_latched_reg*]
set gate_latch_d_pins [get_pins -hierarchical -quiet *enable_latched_reg/D]

set psum_clock_nets [get_nets -hierarchical -quiet *psum_bank_clk*]
set psum_clock_net_pins [get_pins -of_objects $psum_clock_nets]
set psum_clock_driver_pins [filter_collection $psum_clock_net_pins "direction == out"]

set f [open [file join $REPORT_DIR 02_v9p2_structure.rpt] w]
puts $f "V9-P2 clock-gating structure"
puts $f "PSUM FF cells: [sizeof_collection $psum_ff_cells]"
puts $f "PSUM D pins: [sizeof_collection $psum_d_pins]"
puts $f "PSUM CK pins: [sizeof_collection $psum_ck_pins]"
puts $f "Clock-gating latch cells: [sizeof_collection $gate_latch_cells]"
puts $f "Clock-gating latch D pins: [sizeof_collection $gate_latch_d_pins]"
puts $f "psum_bank_clk nets: [sizeof_collection $psum_clock_nets]"
puts $f "psum_bank_clk driver pins: [sizeof_collection $psum_clock_driver_pins]"
close $f

# Do not continue with guessed clock objects if the netlist pattern did
# not find the expected V9-P2 objects.
if {[sizeof_collection $psum_ff_cells] != 8192} {
    error "Expected 8192 PSUM FF cells, found [sizeof_collection $psum_ff_cells]. Check netlist naming/hierarchy."
}
if {[sizeof_collection $gate_latch_cells] != 256} {
    error "Expected 256 clock-gating latches, found [sizeof_collection $gate_latch_cells]. Check netlist naming/hierarchy."
}
if {[sizeof_collection $psum_clock_nets] != 256} {
    error "Expected 256 psum_bank_clk nets, found [sizeof_collection $psum_clock_nets]. Check netlist naming/hierarchy."
}
if {[sizeof_collection $psum_clock_driver_pins] != 256} {
    error "Expected 256 psum_bank_clk driver pins, found [sizeof_collection $psum_clock_driver_pins]. Check driver-pin filtering."
}

# ----------------------------------------------------------------------
# 4. Define one generated clock at each actual psum_bank_clk driver.
#    This gives PrimeTime an explicit clock object at every PSUM clock
#    net. The generated clocks retain the 10 ns relationship to clk.
# ----------------------------------------------------------------------
set master_clk [get_clocks -quiet clk]
if {[sizeof_collection $master_clk] != 1} {
    error "Expected exactly one master clock named clk."
}

set gclk_index 0
foreach_in_collection drv $psum_clock_driver_pins {
    set gclk_name [format "v9p2_psum_gclk_%03d" $gclk_index]
    create_generated_clock -name $gclk_name \
        -source [get_ports clk] \
        -divide_by 1 \
        $drv
    incr gclk_index
}

update_timing

# ----------------------------------------------------------------------
# 5. Report the defined clock objects. Validate coverage with the standard
#    timing reports rather than unsupported get_clocks -of_objects.
# ----------------------------------------------------------------------
set f [open [file join $REPORT_DIR 03_clock_assignment.rpt] w]
puts $f "Master clock count: [sizeof_collection $master_clk]"
puts $f "Generated PSUM clock count: $gclk_index"
puts $f "PSUM CK pins found: [sizeof_collection $psum_ck_pins]"
puts $f "All FF CK pins found: [sizeof_collection $all_ff_ck_pins]"
puts $f ""
puts $f "Clock objects:"
foreach_in_collection c [get_clocks *] {
    puts $f [get_object_name $c]
}
close $f

# ----------------------------------------------------------------------
# 6. Standard STA checks for the complete design.
# ----------------------------------------------------------------------
write_report [file join $REPORT_DIR 04_check_timing.rpt] {
    check_timing -verbose
}
write_report [file join $REPORT_DIR 05_analysis_coverage.rpt] {
    report_analysis_coverage
}
write_report [file join $REPORT_DIR 06_setup_violations.rpt] {
    report_constraint -all_violators
}
write_report [file join $REPORT_DIR 07_setup_worst_paths.rpt] {
    report_timing -delay_type max -max_paths 100 -nworst 1 -path_type full_clock_expanded
}
write_report [file join $REPORT_DIR 08_hold_worst_paths.rpt] {
    report_timing -delay_type min -max_paths 100 -nworst 1 -path_type full_clock_expanded
}

# ----------------------------------------------------------------------
# 7. Focused reports for the new V9-P2 clock-gating paths.
#    The latch D paths are ordinary latch setup/hold paths. The manually
#    coded latch+AND is not assumed to be a library ICG cell.
# ----------------------------------------------------------------------
write_report [file join $REPORT_DIR 09_gate_latch_setup.rpt] {
    report_timing -to $gate_latch_d_pins -delay_type max -max_paths 300 -path_type full_clock_expanded
}
write_report [file join $REPORT_DIR 10_gate_latch_hold.rpt] {
    report_timing -to $gate_latch_d_pins -delay_type min -max_paths 300 -path_type full_clock_expanded
}
write_report [file join $REPORT_DIR 11_psum_setup.rpt] {
    report_timing -to $psum_d_pins -delay_type max -max_paths 300 -path_type full_clock_expanded
}
write_report [file join $REPORT_DIR 12_psum_hold.rpt] {
    report_timing -to $psum_d_pins -delay_type min -max_paths 300 -path_type full_clock_expanded
}
write_report [file join $REPORT_DIR 13_clocks.rpt] {
    report_clock
}

puts "------------------------------------------------------------"
puts "V9-P2 STA setup completed."
puts "Reports: $REPORT_DIR"
puts "Sequential cells: [sizeof_collection $all_seq_cells]"
puts "Edge-triggered registers: [sizeof_collection $all_ff_cells]"
puts "Level-sensitive latches: [sizeof_collection $all_latch_cells]"
puts "PSUM FFs: [sizeof_collection $psum_ff_cells]"
puts "Clock-gating latches: [sizeof_collection $gate_latch_cells]"
puts "Generated PSUM clocks: $gclk_index"
puts "Review reports 04 through 13 before declaring STA PASS."
puts "------------------------------------------------------------"

exit

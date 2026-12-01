# Run only from syn/npu: dc_shell -f ./scripts/run_dc.tcl | tee ./logs/dc_100m.log
# NPU-only; does not modify the RTL or the CPU synthesis flow.
set TOP npu_top
set REPORT_DIR ./reports/100m
set OUTPUT_DIR ./outputs/100m
file mkdir ./reports
file mkdir ./outputs
file mkdir ./logs
file mkdir $REPORT_DIR
file mkdir $OUTPUT_DIR

# Fail explicitly when critical stages fail instead of printing false success.
proc mandatory {title script_body} {
    echo "========== $title =========="
    if {[catch {uplevel 1 $script_body} result]} {
        echo "ERROR at $title: $result"
        exit 1
    }
}
proc optional_report {title script_body} {
    if {[catch {uplevel 1 $script_body} result]} {
        echo "WARNING: report '$title' unavailable: $result"
    }
}

mandatory SETUP {source ./scripts/setup.tcl}
mandatory ANALYZE {analyze -format sverilog -vcs "-f ./scripts/filelist.f"}
mandatory BLACKBOX {
    set_attribute [get_designs npu_mem_1rw_abstract] is_black_box true
    set_dont_touch [get_designs npu_mem_1rw_abstract]
}
mandatory ELABORATE {elaborate $TOP}
mandatory CURRENT_DESIGN {current_design $TOP}
mandatory LINK {link}
mandatory CHECK_DESIGN_PRE {check_design > $REPORT_DIR/check_design_precompile.rpt}
mandatory SOURCE_SDC {source ./constraints/npu_100m.sdc}
mandatory CHECK_TIMING_PRE {check_timing > $REPORT_DIR/check_timing_precompile.rpt}
mandatory COMPILE_ULTRA {compile_ultra}
mandatory CHECK_DESIGN_POST {check_design > $REPORT_DIR/check_design_postcompile.rpt}
mandatory CHECK_TIMING_POST {check_timing > $REPORT_DIR/check_timing_postcompile.rpt}

mandatory REPORT_QOR {report_qor > $REPORT_DIR/qor.rpt}
mandatory REPORT_AREA {report_area -hierarchy > $REPORT_DIR/area.rpt}
mandatory REPORT_TIMING_MAX {
    report_timing -delay_type max -max_paths 30 -nworst 3 -input_pins -nets > $REPORT_DIR/timing_max.rpt
}
mandatory REPORT_CONSTRAINT {
    report_constraint -all_violators > $REPORT_DIR/constraint_violators.rpt
}
mandatory REPORT_REFERENCE {
    report_reference -hierarchy > $REPORT_DIR/reference.rpt
}
optional_report resources {report_resources > $REPORT_DIR/resources.rpt}
optional_report timing_min {
    report_timing -delay_type min -max_paths 20 -input_pins -nets > $REPORT_DIR/timing_min.rpt
}
optional_report timing_summary {
    report_timing -delay_type max -max_paths 5 > $REPORT_DIR/timing_summary.rpt
}
optional_report clocks {report_clock > $REPORT_DIR/clocks.rpt}

mandatory CHANGE_NAMES {change_names -rules verilog -hierarchy}
mandatory WRITE_NETLIST {
    write_file -format verilog -hierarchy -output $OUTPUT_DIR/npu_top_netlist.v
}
mandatory WRITE_DDC {
    write_file -format ddc -hierarchy -output $OUTPUT_DIR/npu_top.ddc
}
mandatory WRITE_SDC {write_sdc $OUTPUT_DIR/npu_top.sdc}

echo "============================================================"
echo "NPU DC 100MHz script finished. Inspect WARNINGS and reports."
echo "Reports: $REPORT_DIR; Outputs: $OUTPUT_DIR"
echo "Memory macro mapping requires separate compatible macro libraries."
echo "============================================================"
exit

# ModelSim/Questa: run from PROJECT_ROOT/tb/npu, after 'do compile.do'.
# Usage: do run_power_activity.do V7.2
#        do run_power_activity.do V7.42
# Keeps original testcase unchanged; VCD includes DUT only (not TB DSRAM).
set test_id "V7.2"
if {[info exists 1]} {set test_id $1}
set case_tag [string map {. _} $test_id]
set activity_dir "../../sta/npu/activity"
file mkdir $activity_dir
set vcd_filename "$activity_dir/v8_${case_tag}_rtl.vcd"
puts "[format {Power VCD: case=%s file=%s} $test_id $vcd_filename]"
vsim -voptargs=+acc work.tb_npu_top +TEST_ID=$test_id
vcd file $vcd_filename
vcd add -r /tb_npu_top/dut/*
run -all
vcd flush
puts "Power VCD saved to $vcd_filename"

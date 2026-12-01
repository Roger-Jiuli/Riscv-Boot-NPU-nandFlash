# Run one testcase.
# Usage:
#   do run.do
#   do run.do V1.1

set test_id "V1.1"

if {[info exists 1]} {
    set test_id $1
}

vsim -voptargs=+acc work.tb_npu_top +TEST_ID=$test_id
run -all
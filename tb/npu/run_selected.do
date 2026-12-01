# Compile once
do compile.do

# Select testcases
set test_list {
    V3.1 V3.2 V3.3 V3.4 V3.5 V3.6 V3.7 V3.8 V3.9 V3.10 V3.11 V3.12 V3.13 V3.14 V3.15 V3.16 V3.17 V3.18 V3.19 V3.20 V3.21 V3.22 V3.23 V3.24 V3.25 V3.26 V3.27 V3.28 V3.29 V3.30 V3.31 V3.32 V3.33 V3.34 V3.35 V3.36 V3.37 V3.38
}

foreach id $test_list {

    echo "=================================="
    echo "RUNNING $id"
    echo "=================================="

    vsim -voptargs=+acc work.tb_npu_top +TEST_ID=$id

    run -all

    quit -sim
}
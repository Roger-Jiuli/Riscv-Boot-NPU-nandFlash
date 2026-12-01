# V1 + V2 protocol regression. Run explicitly from ModelSim.
do compile.do
foreach test_id {
    V1.1 V1.2 V1.3 V1.4 V1.5 V1.6 V1.7 V1.8
    V1.9 V1.10 V1.11 V1.12 V1.13 V1.14
    V1.15 V1.16 V1.17 V1.18 V1.19 V1.20 V1.21 V1.22
    V2.1 V2.2 V2.3 V2.4 V2.5 V2.6 V2.7 V2.8 V2.9 V2.10 V2.11 V2.12
    V2.13 V2.14 V2.15 V2.16 V2.17 V2.18 V2.19 V2.20 V2.21 V2.22
    V2.23 V2.24 V2.25 V2.26 V2.27 V2.28 V2.29 V2.30
} {
    echo "========== RUN $test_id =========="
    vsim -voptargs=+acc work.tb_npu_top +TEST_ID=$test_id
    run -all
    quit -sim
}

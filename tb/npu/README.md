# NPU Verification Testbench — Clean Structure

This directory is the verification environment for the NPU RTL located at:

    ../../rtl/npu

The testbench does not contain a copied RTL baseline. The project RTL remains the single DUT source of truth.

## Directory structure

    tb/npu/
    ├── common/
    │   ├── tb_npu_pkg.sv        # package constants / typedefs / pure package helpers
    │   ├── tb_test_utils.svh     # common testcase tasks/checkers used across V1-V8
    │   ├── tb_data_utils.svh     # common data/reference/memory helper functions/tasks
    │   └── tb_e2e_utils.svh      # shared E2E convolution runner used by V7/V8
    ├── drivers/
    │   ├── tb_reset_driver.sv
    │   └── tb_mmio_driver.sv
    ├── models/
    │   └── tb_dsram_model.sv
    ├── checkers/
    │   ├── tb_protocol_monitor.sv
    │   └── tb_mmio_monitor.sv
    ├── assertions/
    │   └── tb_control_assertions.sv
    ├── top/
    │   └── tb_npu_top.sv
    ├── tests/
    │   ├── v1_test_tasks.svh
    │   ├── v2_test_tasks.svh
    │   ├── v3_test_tasks.svh
    │   ├── v4_test_tasks.svh
    │   ├── v5_test_tasks.svh
    │   ├── v6_test_tasks.svh
    │   ├── v7_test_tasks.svh
    │   ├── v8_test_tasks.svh
    │   ├── testcase_registry.csv
    │   └── verification_scope_and_known_limits.md
    ├── docs/legacy/               # historical generation/compatibility notes only
    ├── compile.do
    ├── run.do
    ├── regression.do
    ├── regression_all.do
    └── files.f

## Dependency direction

Common infrastructure is included before all testcase files:

    tb_npu_pkg.sv
           |
    tb_npu_top.sv
           |
           +-- common/tb_test_utils.svh
           +-- common/tb_data_utils.svh
           +-- common/tb_e2e_utils.svh
           |
           +-- tests/v1_test_tasks.svh
           +-- tests/v2_test_tasks.svh
           +-- tests/v3_test_tasks.svh
           +-- tests/v4_test_tasks.svh
           +-- tests/v5_test_tasks.svh
           +-- tests/v6_test_tasks.svh
           +-- tests/v7_test_tasks.svh
           +-- tests/v8_test_tasks.svh

No V-stage testcase file is used as a common library for another V-stage.

## Test plan mapping

- V1: Reset / MMIO / lifecycle — 22 cases
- V2: Memory protocol / handoff / concurrency — 30 cases
- V3: AddrGen / buffers / layout — 38 cases
- V4: Compute / PE / PSUM — 41 cases
- V5: Scheduling / concurrency — 29 cases
- V6: Postprocess / requant / store — 42 cases
- V7: Directed end-to-end — 47 cases
- V8: Random / stress — 26 cases

Total dynamic cases: 275.

## Compile

From `tb/npu` in ModelSim:

    do compile.do

`compile.do` uses `../../rtl/npu` by default. `NPU_RTL_ROOT` can override it.

## Run one testcase

    do run.do V1.1

## Regression

    do regression.do

runs the V1/V2 foundational regression.

    do regression_all.do

runs the V1-V8 full regression.

## Structural cleanup guarantee

The cleanup from the previous generated package was mechanical:

- 326 original testcase/helper task/function definitions preserved.
- 0 task/function bodies modified during the split.
- 275 dispatch entries preserved and unique.
- V1-V8 testcase counts preserved: 22/30/38/41/29/42/47/26.
- DUT RTL is not included or modified.

The next step is ModelSim qualification, starting with V1.1.

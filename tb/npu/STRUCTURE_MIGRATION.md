# One-time TB Structure Migration

Apply this once to the local `tb/npu` directory.

## Delete obsolete executable testcase files

- `tests/phase2_test_tasks.svh`
- `tests/phase3_test_tasks.svh`
- `tests/phase4_8_test_tasks.svh`

## Add new common files

- `common/tb_test_utils.svh`
- `common/tb_data_utils.svh`
- `common/tb_e2e_utils.svh`

## Add new testcase files

- `tests/v1_test_tasks.svh`
- `tests/v2_test_tasks.svh`
- `tests/v3_test_tasks.svh`
- `tests/v4_test_tasks.svh`
- `tests/v5_test_tasks.svh`
- `tests/v6_test_tasks.svh`
- `tests/v7_test_tasks.svh`
- `tests/v8_test_tasks.svh`

## Replace

- `top/tb_npu_top.sv`

## Keep local working compile script if already validated

The supplied `compile.do` points at `../../rtl/npu`. If the local `compile.do` already compiles successfully against that same RTL tree, it may be kept unchanged.

## Historical docs

Old `phase*.md`, compile-fix notes and generation-stage code maps are not runtime dependencies. In this clean package they are isolated under `docs/legacy/` so they cannot be confused with current V1-V8 structure.

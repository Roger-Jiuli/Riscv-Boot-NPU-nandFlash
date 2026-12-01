# Phase 3 Code Map

| Testcase range | Procedure source | Main DUT path | Main checker |
|---|---|---|---|
| V2.1–V2.12 | `tests/phase3_test_tasks.svh` | Controller bypassed only at Bias Load request; actual `npu_mem_engine` READ worker and DSRAM pins | `tb_protocol_monitor`, DSRAM model, explicit AR/R checks |
| V2.13–V2.22 | `tests/phase3_test_tasks.svh` | Actual `npu_mem_engine` WRITE worker, synchronous OBUF read and DSRAM pins | `tb_protocol_monitor`, DSRAM memory readback, explicit AW/W checks |

Shared infrastructure:
- `models/tb_dsram_model.sv`
- `checkers/tb_protocol_monitor.sv`
- `top/tb_npu_top.sv`
- `tests/testcase_registry.csv`

# Phase 2 Code Map

| Testcase IDs | Procedure source | Shared infrastructure | Primary checks |
|---|---|---|---|
| V1.1–V1.8 | `tests/phase2_test_tasks.svh` | `drivers/tb_reset_driver.sv`, `check_reset_image()` | Reset image, controller FSMs, worker FSMs, sticky flags, OBUF ownership, command/write enables |
| V1.9–V1.14 | `tests/phase2_test_tasks.svh` | `drivers/tb_mmio_driver.sv`, `checkers/tb_mmio_monitor.sv` | Register readback, field decode, byte strobes, RO/reserved semantics, signed multiplier |
| V1.15–V1.22 | `tests/phase2_test_tasks.svh` | Reset/MMIO drivers, `tb_dsram_model.sv`, `tb_control_assertions.sv` | START acceptance, busy/done, run snapshot, controller stage order, OBUF drain, repeated-run recovery |

All 22 procedures are dispatched by `top/tb_npu_top.sv` using `+TEST_ID=V1.x`.

The stage completion force controls are confined to lifecycle test procedures. They intentionally isolate controller scheduling semantics and do not claim to validate the functional datapath workers.

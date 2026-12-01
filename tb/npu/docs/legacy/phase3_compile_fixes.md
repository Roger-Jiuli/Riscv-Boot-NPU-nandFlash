# Phase 3 compile fixes (ModelSim 10.5b)

This revision addresses the compile errors reported from the local ModelSim run:

1. `tb_dsram_model.sv`: changed the behavioral memory process from `always_ff` to `always`. The model initializes `mem[]` in an `initial` block and writes it in the clocked process. `always_ff` prohibits variables written by another process, which caused vlog-7061. This is testbench-only behavioral code, not DUT RTL.
2. `phase3_test_tasks.svh`: changed `start_bias_read` and `prep_store` from automatic to static tasks because their formal arguments are used on the RHS of `force` statements. ModelSim 10.5b rejects automatic variables in force statements.

No DUT RTL was changed. This is a targeted correction for the eight errors in the supplied compile log. It is not a claim that the complete testbench is now compile-clean; run `do compile.do` and report the next diagnostics.

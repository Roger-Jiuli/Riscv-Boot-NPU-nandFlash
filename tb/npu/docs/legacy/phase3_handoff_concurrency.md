# Phase 3 completion — V2.23–V2.30

This update completes the remaining eight Phase 3 cases. It reuses the existing
`tb_npu_top`, DSRAM model, protocol monitor, and Phase 3 task file. The user's
uploaded `compile.do` is preserved byte-for-byte.

| ID | Testcase | Verification intent |
|---|---|---|
| V2.23 | Bias → Input Read Worker Handoff | Complete a Bias burst, return the shared read worker to IDLE, then issue an Input burst. Check both AR commands, Input's two 32-bit IBUF writes, data ordering, completion, and owner transition. |
| V2.24 | Input → Weight Read Worker Handoff | Complete a one-entry native Input load, then issue a Weight burst. Check Input data reaches IBUF and the Weight transaction writes eight OC rows with all eight lanes enabled. |
| V2.25 | Weight → Input Handoff | Complete the 8-IC × 1-KH × 1-KW Weight load, then issue Input. Check both worker completions and their distinct buffer-write paths. |
| V2.26 | Read + Write Concurrent | Accept a read command but withhold RVALID, then execute Output Store while the read transaction remains active. Confirm the independent write worker completes without terminating the read transaction. |
| V2.27 | Read Stalled, Write Running | Hold ARREADY low with ARVALID pending while Output Store completes its AW/W transaction. Then release ARREADY and complete the read. |
| V2.28 | Write Stalled, Read Running | Hold AWREADY low with AWVALID pending while a Bias read completes. Then release AWREADY and complete Store. |
| V2.29 | Both Channels Random Stall | Run a Bias read and Output Store together with deterministic randomized R gaps and WREADY stalls; require all expected beats and both workers to complete. |
| V2.30 | No Duplicate Held Request | Hold Bias request high while the read worker is busy; stall the final R beat, remove the request before the worker returns IDLE, then verify exactly one AR transaction occurred. |

## Testbench access and scope

- V2.23–V2.25 drive the existing Memory Engine worker request/context signals at
  the `npu_top` boundary and observe the real DSRAM interface and buffer write
  ports. They are worker handoff tests, not full controller-scheduled
  convolution runs.
- V2.26–V2.29 use the independent read and write workers concurrently. The
  behavioral DSRAM model has independent read and write activity state.
- V2.30 models the controller's level-held request convention: the request
  remains asserted during worker activity and is withdrawn before the worker
  returns to IDLE. It does not assert that an arbitrarily held request may stay
  high indefinitely after completion.
- Existing DUT RTL, compile script, V1/V2.1–V2.22 procedures, and testcase IDs
  are not modified.

## Verification status

The eight procedures, dispatch entries, and registry mappings are present.
Static consistency checks are not a substitute for ModelSim compilation or
simulation. Run V2.23–V2.30 individually after compiling with the preserved
user-supplied `compile.do`.

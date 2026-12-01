# Verification Scope and Known Limits

This document distinguishes what the generated V3-V8 procedures actually stimulate/check from what still requires deeper closure. `IMPLEMENTED_CODE_NOT_SIMULATED` means an executable procedure and dispatch entry exist; it does not mean the testcase has passed.

## Phase-specific scope

### V3 — AddrGen / Buffer / Layout
- Bias Buffer writes are driven through the integrated Bias Buffer port and read back from the real lane storage.
- IBUF writes, eight-bank synchronous reads, and selected row-base metadata writes are driven through integrated ports.
- AddrGen input-union geometry, in-bounds decisions, native/RGB base address outputs and selected WBUF row calculations are checked.
- WBUF eight-bank writes/readback and OBUF 64-bit writes/synchronous readback are checked.

Known limits:
- The padding cases check AddrGen bounds/geometry. They do not yet instrument a complete Memory Engine run to prove that every out-of-bounds pixel causes zero DSRAM read commands.
- RGB cases check the address/mode outputs; a dedicated byte-by-byte RGB pack checker across every lane is still needed for full closure.
- Producer/consumer ownership metadata checks are narrower than a full concurrent OBUF ownership stress test.

### V4 — Compute Datapath
- The actual 8x8 PE Array is driven at its C2 interface.
- All 64 PE PSUM values are checked for the directed MAC vectors and valid masks.
- Four PSUM banks are selected and checked; near-INT32 boundary cases seed one PE's PSUM immediately before a real MAC edge.
- C3 commit-valid and last-commit behavior is checked.

Known limits:
- V4.36-V4.39 isolate C3 commit tracking; they do not independently stall and observe every C0, C1 and C2 stage with a complete sequencer-driven token stream.
- P-count boundary IDs exercise batch selection and masks, but a full 1/7/8/9/15/16/17/24/31/32 sequencer request-stream scoreboard remains a deeper closure item.

### V5 — Controller / Scheduling / Concurrency
- Real Controller completion latches are checked for sticky capture and input-only / weight prefetch event cases.
- Selected launch, context-known and OBUF ownership invariants are checked against the integrated Controller.

Known limits:
- Several V5 cases use state injection to isolate event-capture logic. They are not equivalent to a full autonomous multi-tile scheduling regression.
- Full cycle-accurate Load(n+1) || Compute(n) || Store(n-1) overlap scoreboard, all P_TILE × OC_TILE nested-loop transitions, and exhaustive no-free-OBUF backpressure remain sign-off work.

### V6 — Postprocess / Store
- The real Requant Unit is driven with signed arithmetic vectors.
- The independent testbench reference function checks Bias addition, signed multiplication, ties-away-from-zero rounding and INT8 saturation.
- OBUF writes, P scan addresses, invalid OC zeroing, and selected Store AddrGen row-address equations are checked.

Known limits:
- Full byte-lane WSTRB verification remains covered by V2.20 and should be cross-correlated with V6 tail scenarios during regression.
- P-index to PSUM batch/lane selection needs a dedicated per-P varied-data scoreboard for complete closure; current scan cases use a uniform directed PSUM vector.

### V7 — End-to-End Directed
- Actual MMIO programming starts the integrated NPU.
- The behavioral DSRAM is initialized with deterministic signed input and weight patterns and zero Bias.
- The actual Memory Engine, IBUF/WBUF/BBUF, Compute, Requant, OBUF and Store paths execute.
- Stored output bytes are compared against an independently calculated software-style convolution result.
- Configurations cover K1/K3, stride, padding, channel tails, P_TILE boundaries, OC_TILE boundaries, RGB mode and residency modes.

Known limits:
- The Golden dataset uses deterministic patterned data and zero Bias; arbitrary random Bias and independently randomized per-lane data should be added for broader arithmetic diversity.
- V7.46 requires actual read/write worker overlap to be observed; if the chosen RTL schedule does not overlap for that geometry, the testcase correctly fails rather than silently passing.

### V8 — Random / Stress / Coverage
- Seeded deterministic data patterns run through the same end-to-end Golden checker.
- V8.6-V8.9 apply 30-cycle AR, RVALID, AWREADY and WREADY stalls.
- V8.11/V8.12/V8.13 run 100/500/1000 jobs.
- V8.26 asserts reset after run activity has started and checks idle recovery.

Known limits:
- V8.2-V8.5 use the DSRAM model's current pseudo-random stall controls; they do not implement exact calibrated 10/25/50/75 percent probability distributions.
- The generated regression is not a replacement for functional/code coverage instrumentation and coverage closure.
- ModelSim 10.5b compilation and execution have not been run in the generation environment.

## Status interpretation

- `IMPLEMENTED_CODE_NOT_SIMULATED`: procedure, dispatch and registry mapping exist; local compile/simulation is still required.
- `PASS`: must only be assigned after the testcase has run in the user's ModelSim environment and the transcript shows all checkers passed.
- A complete sign-off still requires assertion review, coverage closure, waveform review for failures, and a disposition for every known limitation above.

# V3-V8 execution notes

## What is implemented

- V3: direct tests through the integrated IBUF/WBUF/BBUF/OBUF ports and the integrated AddrGen outputs.
- V4: actual 8x8 `pe_array` MAC enables, PSUM storage and C3 commit outputs are checked.
- V5: Controller completion-latch and ownership-related state checks use the real Controller instance. State injection is used for isolated event-capture checks and is explicitly identified in the procedure. It is not presented as a full scheduler proof.
- V6: the actual `requant_unit` is driven with directed arithmetic vectors; an independent testbench reference function checks rounding and saturation and OBUF writes.
- V7: end-to-end tests program MMIO, initialize the behavioral DSRAM, run the actual top-level NPU and compare stored output bytes against a software-style convolution reference.
- V8: deterministic seed sweep and backpressure regression run through the same end-to-end path. V8.11/V8.12/V8.13 use 100/500/1000 jobs respectively. V8.6-V8.9 apply 30-cycle deterministic AR, RVALID, AW and WREADY stalls respectively; V8.10 applies randomized read/write stalls; V8.26 resets during an active run.

## Important limits

- The project has not been compiled or simulated in ModelSim 10.5b in this environment.
- A generated task being present is not evidence of PASS. Run each testcase and retain the transcript.
- The E2E golden uses a deterministic signed input/weight pattern and zero Bias with MUL=1/SHIFT=0. It is an independent functional reference for the exercised configuration; it is not a substitute for arithmetic unit corner cases in V4/V6.
- The DSRAM behavioral model uses a fixed 65536-word memory. The E2E configurations are intentionally kept within that address range.
- State-injection checks in V5 verify selected Controller event-capture/ownership invariants; they do not replace full end-to-end scheduling and overlap coverage.
- V8 long regression counts are deliberately large. Start with V8.1-V8.5 and use the full IDs for long regression runs.

- V4.24/V4.25 seed one PE's local PSUM register immediately before a real MAC edge to exercise INT32 near-boundary accumulation. The expected post-edge values are checked against two's-complement 32-bit arithmetic.
- V6.40-V6.42 check the integrated AddrGen Store row address equation for multi-row, multi-P_TILE and multi-OC_TILE contexts.

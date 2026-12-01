# Phase 3 — Memory Read/Write Protocol

Phase 3 adds V2.1–V2.22. The tests exercise the actual `npu_mem_engine` read and write workers through `npu_top`, with a controllable behavioral DSRAM model.

| ID | Testcase | What it verifies |
|---|---|---|
| V2.1 | AR Immediate Accept | AR command is accepted immediately and presents the expected address and beat count. |
| V2.2 | AR Stall 1 Cycle | ARVALID and its payload remain asserted/stable for a one-cycle address-channel stall. |
| V2.3 | AR Stall Long | A 25-cycle ARREADY stall does not lose or mutate the pending read command. |
| V2.4 | Consecutive Read Transactions | A completed Bias burst can be followed by a second burst with a different address and length. |
| V2.5 | AR Payload Stability | Extended stall checks ARADDR/ARLEN stability over 40 cycles. |
| V2.6 | Continuous RVALID | The model returns adjacent read beats without inserting bubbles; all expected handshakes complete. |
| V2.7 | Random RVALID Gaps | Deterministic pseudo-random gaps are inserted between R beats; the worker must consume all beats. |
| V2.8 | Single-beat Read | One-beat burst uses ARLEN=1 and terminates correctly on its first beat. |
| V2.9 | Multi-beat Read | Eight-beat burst completes with the expected beat count. |
| V2.10 | RLAST Exact Final Beat | Four-beat burst checks RLAST on exactly the final accepted beat. |
| V2.11 | Read Data Hold | Downstream RREADY is held low for five cycles; RVALID/RDATA/RLAST must remain stable until acceptance. |
| V2.12 | Read Burst Boundary | Back-to-back Bias bursts do not mix their final/first beat boundaries. |
| V2.13 | AW Immediate Accept | AW command is accepted immediately with the expected row burst size. |
| V2.14 | AW Stall | One-cycle AWREADY stall preserves AWVALID and address/length. |
| V2.15 | Long AW Stall | Thirty-cycle AWREADY stall preserves the pending command. |
| V2.16 | Consecutive AW | Two row bursts are emitted as independent AW transactions. |
| V2.17 | WREADY Always High | Four W beats complete without backpressure for a two-column row. |
| V2.18 | WREADY Random Stall | Deterministic pseudo-random WREADY stalls do not change held WDATA/WSTRB/WLAST. |
| V2.19 | WLAST Exact Final Beat | Three-column row emits six W beats with WLAST only on beat six. |
| V2.20 | WSTRB Functional | Partial OC mask updates only enabled bytes in the behavioral DSRAM model. |
| V2.21 | Low32 / High32 Ordering | One 64-bit OBUF entry is stored low 32 bits first, then high 32 bits. |
| V2.22 | Row-to-row Store | Two row bursts use distinct AddrGen-derived row addresses and correct burst lengths. |

## Shared infrastructure changes

- `tb_dsram_model.sv` now has independent ARREADY, AWREADY, WREADY, RVALID-gap and randomized W-stall controls.
- `tb_protocol_monitor.sv` now checks AR/AW/W/R payload stability, RLAST and WLAST against accepted burst beat counts, and illegal overlapping transactions.
- `phase3_test_tasks.svh` contains the 22 testcase procedures.
- `regression.do` now includes V1 and V2 testcase IDs.

## Scope and limitations

The read protocol family uses the real Bias Load worker as a compact source of read bursts. This validates the shared DSRAM read channel and worker handshake behavior, not all Input/Weight address-generation cases; those belong to later Buffer/AddrGen phases.

The write protocol family activates the real Output Store worker and preloads the OBUF bank for deterministic traffic. Store tests therefore exercise the real AW/W worker, OBUF synchronous read latency, WSTRB and data ordering.

V2.11 deliberately forces the top-level `mem_rready` low to create a controlled downstream stall. It tests the DSRAM response hold contract and the worker's behavior under a blocked R channel; it does not claim that the Bias worker naturally generates RREADY backpressure.

No compile or simulation was run during generation. The Phase 3 procedures are code-complete pending local ModelSim compilation and execution.

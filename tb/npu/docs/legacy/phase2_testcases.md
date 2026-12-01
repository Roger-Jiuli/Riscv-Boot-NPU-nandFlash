# Phase 2 — Reset, MMIO and Lifecycle Testcases

Phase 2 implements V1.1–V1.22 from the Master List. All tests are selected with `+TEST_ID=V1.x`.

| ID | Testcase | Procedure | What is checked |
|---|---|---|---|
| V1.1 | Power-on Reset | `run_v1_1_power_on_reset` | Reset values of controller/worker FSMs, OBUF ownership, seen flags, runtime and programming context, memory command outputs and buffer write enables; then idle behavior after release. |
| V1.2 | Reset Hold | `run_v1_2_reset_hold` | Repeatedly samples the reset image throughout a 32-cycle reset assertion and checks no state or command activity escapes reset. |
| V1.3 | Reset Release | `run_v1_3_reset_release` | Checks the design remains idle after deassertion with no unsolicited START, memory command or status activity. |
| V1.4 | Reset During Idle | `run_v1_4_reset_during_idle` | Programs configuration while idle, reasserts reset, and verifies both programming registers and runtime snapshot return to reset values. |
| V1.5 | Reset During Load | `run_v1_5_reset_during_load` | Holds the controller in Bias Load, asserts reset, and checks controller, read/write workers, buffer write enables and ownership are cleared. |
| V1.6 | Reset During Compute | `run_v1_6_reset_during_compute` | Advances through Bias/Input/Weight prefill into the final compute wait, holds the Sequencer in `SEQ_ISSUE` with request backpressure, then resets and checks Sequencer and controller return to idle. |
| V1.7 | Reset During Postprocess | `run_v1_7_reset_during_postprocess` | Drives the controller's Compute completion handshake to enter Postprocess, resets while Postprocess is active, and checks PP/OBUF state clears. |
| V1.8 | Reset During Store | `run_v1_8_reset_during_store` | Drives Postprocess completion, holds the independent Store worker in its wait state, resets, and checks OBUF ownership and write worker are cleared. |
| V1.9 | RW Register Basic | `run_v1_9_rw_register_basic` | Writes and reads every software-visible RW configuration register, then checks key decoded fields and signed Requant configuration. |
| V1.10 | Partial WSTRB | `run_v1_10_partial_wstrb` | Writes one byte lane at a time and checks enabled bytes update while disabled bytes retain their previous values; zero WSTRB must have no effect. |
| V1.11 | RO Register Access | `run_v1_11_ro_register_access` | Writes STATUS and verifies it is unchanged; confirms CTRL reads as zero and a zero START bit does not launch the NPU. |
| V1.12 | Reserved Address Access | `run_v1_12_reserved_address_access` | Reads and writes multiple reserved offsets, checks reads return zero and valid configuration registers remain unchanged. |
| V1.13 | Signed Requant Register | `run_v1_13_signed_requant_register` | Exercises negative and extreme signed 32-bit multipliers and checks signed decode without truncation. |
| V1.14 | Boundary Field Value | `run_v1_14_boundary_field_value` | Exercises minimum/maximum values in packed H/W, kernel, P_TILE and 6-bit shift fields and checks field slicing. |
| V1.15 | Single START | `run_v1_15_single_start` | Accepts one START, checks runtime configuration capture, then advances the one-tile lifecycle through Bias, Input, Weight, Compute, Postprocess and Store to completion. |
| V1.16 | START While Busy | `run_v1_16_start_while_busy` | Holds the active job in Bias Load, issues another START, and checks the second command is rejected without restarting or changing the active context. |
| V1.17 | Config Write While Busy | `run_v1_17_config_write_while_busy` | Writes programming registers during an active job and checks live configuration changes while the already-latched run context remains unchanged. |
| V1.18 | DONE Semantics | `run_v1_18_done_semantics` | Checks DONE becomes asserted at completion and remains sticky until a subsequent accepted START; also checks STATUS visibility. |
| V1.19 | BUSY Semantics | `run_v1_19_busy_semantics` | Samples BUSY across load, compute, postprocess and output drain, then checks it deasserts only after the output bank is released and the job returns idle. |
| V1.20 | Back-to-back Run Same Config | `run_v1_20_back_to_back_same_config` | Runs two jobs without reset using identical configuration and checks DONE clear/reassert, new START acceptance and context relatching. |
| V1.21 | Back-to-back Run Different Config | `run_v1_21_back_to_back_different_config` | Runs a second job without reset using changed tensor channel counts, base address and signed multiplier; checks new runtime context is captured. |
| V1.22 | Repeated Runs × N | `run_v1_22_repeated_runs` | Executes five jobs without reset with changing base/multiplier values and checks readiness and BUSY/DONE lifecycle on every iteration. |

## Important methodology note

The lifecycle-only tests use hierarchical force on stage `*_done` handshakes to move the Controller through its scheduler states deterministically. This isolates Controller lifecycle behavior; it does **not** claim to verify the functional correctness of Bias/Input/Weight loading, MAC computation, Requant arithmetic or Store data movement. Those are covered by later Memory, Compute, Postprocess and End-to-End phases.

V1.6 verifies reset while the controller is in its final Compute wait state after the Compute Sequencer has been launched. V1.7 and V1.8 inject the corresponding completion handshakes to reach Postprocess and Store deterministically.

No compile or simulation was run during generation. These are implemented procedures pending local ModelSim compilation and execution.

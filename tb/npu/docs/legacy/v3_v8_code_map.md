# V3-V8 Testcase Implementation Map
This file maps every planned V3-V8 testcase to an executable task procedure.
All new tests run under the existing `tb_npu_top`; no new compile.do source list is required.
The test procedures drive the existing DUT hierarchy and reuse the Phase 1-3 drivers, DSRAM model, monitors and check helpers.

## Phase mapping

### V3
| ID | Testcase | Procedure | Primary checks |
|---|---|---|---|
| V3.1 | Bias Load 8 OC | `run_v3_1_bias_load_8_oc` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.2 | Bias OC Tail | `run_v3_2_bias_oc_tail` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.3 | Bias Base Offset | `run_v3_3_bias_base_offset` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.4 | IBUF Single Entry | `run_v3_4_ibuf_single_entry` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.5 | Low/High Half Ordering | `run_v3_5_low_high_half_ordering` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.6 | IBUF 8-bank Basic Mapping | `run_v3_6_ibuf_8_bank_basic_mapping` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.7 | Row Base Metadata | `run_v3_7_row_base_metadata` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.8 | Multi-row Input Union | `run_v3_8_multi_row_input_union` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.9 | Multi-bank Compute Read | `run_v3_9_multi_bank_compute_read` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.10 | P Tail Read | `run_v3_10_p_tail_read` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.11 | IC Tail Input | `run_v3_11_ic_tail_input` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.12 | Padding Top | `run_v3_12_padding_top` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.13 | Padding Bottom | `run_v3_13_padding_bottom` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.14 | Padding Left | `run_v3_14_padding_left` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.15 | Padding Right | `run_v3_15_padding_right` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.16 | Padding Corner | `run_v3_16_padding_corner` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.17 | Padding No DSRAM Access | `run_v3_17_padding_no_dsram_access` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.18 | RGB888 Basic | `run_v3_18_rgb888_basic` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.19 | RGB High Lanes Zero | `run_v3_19_rgb_high_lanes_zero` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.20 | RGB Two-half Write | `run_v3_20_rgb_two_half_write` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.21 | Cin=3 Native Mode | `run_v3_21_cin_eq_3_native_mode` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.22 | WBUF 8 OC Banks | `run_v3_22_wbuf_8_oc_banks` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.23 | Kernel Row/Col Mapping | `run_v3_23_kernel_row_col_mapping` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.24 | IC Lane Mapping | `run_v3_24_ic_lane_mapping` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.25 | Ping/Pong Alternation | `run_v3_25_ping_pong_alternation` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.26 | Streaming Slot | `run_v3_26_streaming_slot` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.27 | Residency Slot Mapping | `run_v3_27_residency_slot_mapping` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.28 | Residency Exact Capacity | `run_v3_28_residency_exact_capacity` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.29 | Residency Below Capacity | `run_v3_29_residency_below_capacity` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.30 | Residency Above Capacity | `run_v3_30_residency_above_capacity` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.31 | OC Tail Weight Bank | `run_v3_31_oc_tail_weight_bank` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.32 | OBUF Single Write | `run_v3_32_obuf_single_write` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.33 | Byte Lane Ordering | `run_v3_33_byte_lane_ordering` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.34 | OBUF 32 Entries | `run_v3_34_obuf_32_entries` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.35 | OBUF Sync Read | `run_v3_35_obuf_sync_read` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.36 | Ping/Pong Producer Switch | `run_v3_36_ping_pong_producer_switch` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.37 | Bank Context Snapshot | `run_v3_37_bank_context_snapshot` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |
| V3.38 | Producer/Consumer Isolation | `run_v3_38_producer_consumer_isolation` | AddrGen_outputs;buffer_write_readback;bank_lane_mapping;metadata;tail_and_padding |

### V4
| ID | Testcase | Procedure | Primary checks |
|---|---|---|---|
| V4.1 | + × + | `run_v4_1_x` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.2 | + × - | `run_v4_2_x` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.3 | - × + | `run_v4_3_x` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.4 | - × - | `run_v4_4_x` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.5 | -128 × -128 | `run_v4_5_128_x_128` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.6 | -128 × 127 | `run_v4_6_128_x_127` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.7 | 127 × 127 | `run_v4_7_127_x_127` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.8 | Zero Input | `run_v4_8_zero_input` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.9 | Zero Weight | `run_v4_9_zero_weight` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.10 | Single PE Effective | `run_v4_10_single_pe_effective` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.11 | 8 P × 1 OC | `run_v4_11_8_p_x_1_oc` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.12 | 1 P × 8 OC | `run_v4_12_1_p_x_8_oc` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.13 | Full 8×8 | `run_v4_13_full_8x8` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.14 | Input Broadcast | `run_v4_14_input_broadcast` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.15 | Weight Broadcast | `run_v4_15_weight_broadcast` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.16 | PSUM Clear | `run_v4_16_psum_clear` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.17 | 1 C_BLOCK Accumulate | `run_v4_17_1_c_block_accumulate` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.18 | 2 C_BLOCK Accumulate | `run_v4_18_2_c_block_accumulate` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.19 | 3+ C_BLOCK Accumulate | `run_v4_19_3_c_block_accumulate` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.20 | Max C_BLOCK Count | `run_v4_20_max_c_block_count` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.21 | Negative PSUM | `run_v4_21_negative_psum` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.22 | Positive PSUM | `run_v4_22_positive_psum` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.23 | Mixed-sign PSUM | `run_v4_23_mixed_sign_psum` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.24 | Near INT32 Positive Limit | `run_v4_24_near_int32_positive_limit` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.25 | Near INT32 Negative Limit | `run_v4_25_near_int32_negative_limit` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.26 | P=1 | `run_v4_26_p_eq_1` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.27 | P=7 | `run_v4_27_p_eq_7` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.28 | P=8 | `run_v4_28_p_eq_8` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.29 | P=9 | `run_v4_29_p_eq_9` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.30 | P=15 | `run_v4_30_p_eq_15` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.31 | P=16 | `run_v4_31_p_eq_16` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.32 | P=17 | `run_v4_32_p_eq_17` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.33 | P=24 | `run_v4_33_p_eq_24` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.34 | P=31 | `run_v4_34_p_eq_31` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.35 | P=32 | `run_v4_35_p_eq_32` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.36 | C0 Last Not Done | `run_v4_36_c0_last_not_done` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.37 | C1 Last Not Done | `run_v4_37_c1_last_not_done` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.38 | C2 Last Not Done | `run_v4_38_c2_last_not_done` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.39 | Final C3 Commit Done | `run_v4_39_final_c3_commit_done` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.40 | Pipeline Continuous Valid | `run_v4_40_pipeline_continuous_valid` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |
| V4.41 | Pipeline Tail Mask | `run_v4_41_pipeline_tail_mask` | PE_array_MAC;PSUM_registers;valid_masks;C3_commit |

### V5
| ID | Testcase | Procedure | Primary checks |
|---|---|---|---|
| V5.1 | Compute First | `run_v5_1_compute_first` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.2 | Prefetch First | `run_v5_2_prefetch_first` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.3 | Same-cycle Done | `run_v5_3_same_cycle_done` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.4 | Compute Much Earlier | `run_v5_4_compute_much_earlier` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.5 | Prefetch Much Earlier | `run_v5_5_prefetch_much_earlier` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.6 | Input-only Prefetch | `run_v5_6_input_only_prefetch` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.7 | Input + Weight Prefetch | `run_v5_7_input_weight_prefetch` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.8 | Residency Skip Weight | `run_v5_8_residency_skip_weight` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.9 | Last C_BLOCK No Prefetch | `run_v5_9_last_c_block_no_prefetch` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.10 | First C_BLOCK Prefill | `run_v5_10_first_c_block_prefill` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.11 | Prefill Weight after Input | `run_v5_11_prefill_weight_after_input` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.12 | 2 C_BLOCK Ping/Pong | `run_v5_12_2_c_block_ping_pong` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.13 | 3 C_BLOCK Ping/Pong | `run_v5_13_3_c_block_ping_pong` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.14 | 4+ C_BLOCK Ping/Pong | `run_v5_14_4_c_block_ping_pong` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.15 | Residency Ping/Pong Selection | `run_v5_15_residency_ping_pong_selection` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.16 | Single P_TILE | `run_v5_16_single_p_tile` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.17 | Two P_TILE | `run_v5_17_two_p_tile` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.18 | Multiple P_TILE | `run_v5_18_multiple_p_tile` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.19 | Single OC_TILE | `run_v5_19_single_oc_tile` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.20 | Multiple OC_TILE | `run_v5_20_multiple_oc_tile` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.21 | P_TILE × OC_TILE Nested Loop | `run_v5_21_p_tile_x_oc_tile_nested_loop` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.22 | Last P_TILE Tail | `run_v5_22_last_p_tile_tail` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.23 | Last OC_TILE Tail | `run_v5_23_last_oc_tile_tail` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.24 | PP while Previous Store | `run_v5_24_pp_while_previous_store` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.25 | Compute while Store | `run_v5_25_compute_while_store` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.26 | Load + Compute + Store Concurrent | `run_v5_26_load_compute_store_concurrent` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.27 | Store Slower Than Compute | `run_v5_27_store_slower_than_compute` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.28 | No Free OBUF | `run_v5_28_no_free_obuf` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |
| V5.29 | Store Bank Context Stable | `run_v5_29_store_bank_context_stable` | controller_state;done_seen_latches;prefetch_compute_order;obuf_ownership |

### V6
| ID | Testcase | Procedure | Primary checks |
|---|---|---|---|
| V6.1 | Bias Zero | `run_v6_1_bias_zero` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.2 | Positive Bias | `run_v6_2_positive_bias` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.3 | Negative Bias | `run_v6_3_negative_bias` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.4 | MUL=1 SHIFT=0 | `run_v6_4_mul_eq_1_shift_eq_0` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.5 | MUL=0 | `run_v6_5_mul_eq_0` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.6 | Negative MUL | `run_v6_6_negative_mul` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.7 | SHIFT=0 | `run_v6_7_shift_eq_0` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.8 | Small SHIFT | `run_v6_8_small_shift` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.9 | Large SHIFT | `run_v6_9_large_shift` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.10 | Positive < Half | `run_v6_10_positive_half` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.11 | Positive Exact Half | `run_v6_11_positive_exact_half` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.12 | Positive > Half | `run_v6_12_positive_half` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.13 | Negative < Half | `run_v6_13_negative_half` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.14 | Negative Exact Half | `run_v6_14_negative_exact_half` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.15 | Negative > Half | `run_v6_15_negative_half` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.16 | +126 | `run_v6_16_126` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.17 | +127 | `run_v6_17_127` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.18 | +128 | `run_v6_18_128` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.19 | Large Positive | `run_v6_19_large_positive` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.20 | -127 | `run_v6_20_127` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.21 | -128 | `run_v6_21_128` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.22 | -129 | `run_v6_22_129` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.23 | Large Negative | `run_v6_23_large_negative` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.24 | P=1 Scan | `run_v6_24_p_eq_1_scan` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.25 | P=8 Scan | `run_v6_25_p_eq_8_scan` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.26 | P=9 Scan | `run_v6_26_p_eq_9_scan` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.27 | P=32 Scan | `run_v6_27_p_eq_32_scan` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.28 | p_idx→batch/lane Mapping | `run_v6_28_p_idxtobatch_lane_mapping` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.29 | Invalid OC Zero | `run_v6_29_invalid_oc_zero` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.30 | Final Write = Done | `run_v6_30_final_write_eq_done` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.31 | Cout Tail=1 | `run_v6_31_cout_tail_eq_1` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.32 | Cout Tail=2 | `run_v6_32_cout_tail_eq_2` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.33 | Cout Tail=3 | `run_v6_33_cout_tail_eq_3` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.34 | Cout Tail=4 | `run_v6_34_cout_tail_eq_4` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.35 | Cout Tail=5 | `run_v6_35_cout_tail_eq_5` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.36 | Cout Tail=6 | `run_v6_36_cout_tail_eq_6` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.37 | Cout Tail=7 | `run_v6_37_cout_tail_eq_7` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.38 | Cout Tail=8 | `run_v6_38_cout_tail_eq_8` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.39 | P Tail No Extra Entry | `run_v6_39_p_tail_no_extra_entry` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.40 | Multi-row Store | `run_v6_40_multi_row_store` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.41 | Multi-P_TILE Store Address | `run_v6_41_multi_p_tile_store_address` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |
| V6.42 | Multi-OC_TILE Store Address | `run_v6_42_multi_oc_tile_store_address` | requant_golden;rounding;saturation;OBUF_write_sequence;tail_zeroing |

### V7
| ID | Testcase | Procedure | Primary checks |
|---|---|---|---|
| V7.1 | K1, Cin=1, Cout=1, P=1 | `run_v7_1_k1_cin_eq_1_cout_eq_1_p_eq_1` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.2 | K1, Cin=8, Cout=8, Single P_TILE | `run_v7_2_k1_cin_eq_8_cout_eq_8_single_p_tile` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.3 | K1, Cin=16, Cout=8, Multi C_BLOCK | `run_v7_3_k1_cin_eq_16_cout_eq_8_multi_c_block` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.4 | K1, Cin=8, Cout=16, Multi OC_TILE | `run_v7_4_k1_cin_eq_8_cout_eq_16_multi_oc_tile` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.5 | K1, Cin=16, Cout=16 | `run_v7_5_k1_cin_eq_16_cout_eq_16` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.6 | Cin=7 | `run_v7_6_cin_eq_7` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.7 | Cin=9 | `run_v7_7_cin_eq_9` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.8 | Cin=13 | `run_v7_8_cin_eq_13` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.9 | Cout=5 | `run_v7_9_cout_eq_5` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.10 | Cout=9 | `run_v7_10_cout_eq_9` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.11 | Cin=13, Cout=5 | `run_v7_11_cin_eq_13_cout_eq_5` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.12 | Cin=17, Cout=13 | `run_v7_12_cin_eq_17_cout_eq_13` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.13 | P Count < 8 | `run_v7_13_p_count_8` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.14 | P Count = 8 | `run_v7_14_p_count_eq_8` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.15 | P Count = 9 | `run_v7_15_p_count_eq_9` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.16 | P Count = 31 | `run_v7_16_p_count_eq_31` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.17 | P Count = 32 | `run_v7_17_p_count_eq_32` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.18 | Two P_TILE | `run_v7_18_two_p_tile` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.19 | 3+ P_TILE | `run_v7_19_3_p_tile` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.20 | Tiny Last P_TILE | `run_v7_20_tiny_last_p_tile` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.21 | K3 No Padding | `run_v7_21_k3_no_padding` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.22 | K3 Pad=1 | `run_v7_22_k3_pad_eq_1` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.23 | K3 + IC Tail | `run_v7_23_k3_ic_tail` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.24 | K3 + OC Tail | `run_v7_24_k3_oc_tail` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.25 | K3 + P Tail | `run_v7_25_k3_p_tail` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.26 | K3 + Multi P_TILE | `run_v7_26_k3_multi_p_tile` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.27 | K3 + Multi C_BLOCK + Multi OC_TILE | `run_v7_27_k3_multi_c_block_multi_oc_tile` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.28 | K1 Stride2 | `run_v7_28_k1_stride2` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.29 | K3 Stride2 No Pad | `run_v7_29_k3_stride2_no_pad` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.30 | K3 Stride2 Pad1 | `run_v7_30_k3_stride2_pad1` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.31 | Stride2 + P Tail | `run_v7_31_stride2_p_tail` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.32 | Residency ON, 2 C_BLOCK | `run_v7_32_residency_on_2_c_block` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.33 | Residency ON, Multi P_TILE | `run_v7_33_residency_on_multi_p_tile` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.34 | Residency ON, Multi OC_TILE | `run_v7_34_residency_on_multi_oc_tile` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.35 | Residency Exact Capacity | `run_v7_35_residency_exact_capacity` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.36 | Residency Just Over Capacity | `run_v7_36_residency_just_over_capacity` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.37 | Streaming vs Residency Equivalence | `run_v7_37_streaming_vs_residency_equivalence` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.38 | RGB888 K1 | `run_v7_38_rgb888_k1` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.39 | RGB888 K3 Pad1 | `run_v7_39_rgb888_k3_pad1` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.40 | RGB888 Multi P_TILE | `run_v7_40_rgb888_multi_p_tile` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.41 | RGB888 + Cout Tail | `run_v7_41_rgb888_cout_tail` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.42 | Multi P_TILE + Multi C_BLOCK + Multi OC_TILE | `run_v7_42_multi_p_tile_multi_c_block_multi_oc_tile` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.43 | Full Multi-dim + Residency | `run_v7_43_full_multi_dim_residency` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.44 | Full Multi-dim + IC/OC Tail | `run_v7_44_full_multi_dim_ic_oc_tail` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.45 | Full Multi-dim + Padding | `run_v7_45_full_multi_dim_padding` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.46 | Full Multi-dim + Store Overlap | `run_v7_46_full_multi_dim_store_overlap` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |
| V7.47 | Maximum Complexity Directed Case | `run_v7_47_maximum_complexity_directed_case` | MMIO_to_DSRAM_to_Buffer_to_Compute_to_Postprocess_to_Store;software_golden |

### V8
| ID | Testcase | Procedure | Primary checks |
|---|---|---|---|
| V8.1 | 0% Stall Baseline | `run_v8_1_0_stall_baseline` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.2 | 10% Random Stall | `run_v8_2_10_random_stall` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.3 | 25% Random Stall | `run_v8_3_25_random_stall` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.4 | 50% Random Stall | `run_v8_4_50_random_stall` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.5 | 75% Random Stall | `run_v8_5_75_random_stall` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.6 | Long Deterministic AR Stall | `run_v8_6_long_deterministic_ar_stall` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.7 | Long Deterministic R Gap | `run_v8_7_long_deterministic_r_gap` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.8 | Long Deterministic AW Stall | `run_v8_8_long_deterministic_aw_stall` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.9 | Long Deterministic W Stall | `run_v8_9_long_deterministic_w_stall` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.10 | Simultaneous Read/Write Severe Stall | `run_v8_10_simultaneous_read_write_severe_stall` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.11 | 100 Constrained-random Convs | `run_v8_11_100_constrained_random_convs` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.12 | 500 Constrained-random Convs | `run_v8_12_500_constrained_random_convs` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.13 | 1000+ Nightly Regression | `run_v8_13_1000_nightly_regression` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.14 | Random Tail-biased Regression | `run_v8_14_random_tail_biased_regression` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.15 | Random P_TILE Boundary-biased | `run_v8_15_random_p_tile_boundary_biased` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.16 | Random Residency Boundary-biased | `run_v8_16_random_residency_boundary_biased` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.17 | Random Arithmetic Extreme-biased | `run_v8_17_random_arithmetic_extreme_biased` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.18 | Random Saturation-biased | `run_v8_18_random_saturation_biased` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.19 | Random Padding/Stride Combos | `run_v8_19_random_padding_stride_combos` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.20 | Random Memory Timing Seed Sweep | `run_v8_20_random_memory_timing_seed_sweep` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.21 | 100 Runs without Reset | `run_v8_21_100_runs_without_reset` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.22 | Alternating Tiny/Large Layer | `run_v8_22_alternating_tiny_large_layer` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.23 | Alternating Residency/Streaming | `run_v8_23_alternating_residency_streaming` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.24 | Alternating RGB/Native | `run_v8_24_alternating_rgb_native` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.25 | Reset Between Random Runs | `run_v8_25_reset_between_random_runs` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |
| V8.26 | Reset During Random Phase | `run_v8_26_reset_during_random_phase` | seeded_random_end_to_end;DSRAM_backpressure;output_golden;repeated_run_state |

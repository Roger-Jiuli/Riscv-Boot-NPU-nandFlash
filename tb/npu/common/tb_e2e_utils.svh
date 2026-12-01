// Shared NPU stimulus/observation engine. E2E Golden is exclusive to V7/V8.
// The original run_e2e_conv entry point is preserved.  The core variant only
// adds reset/finish control so repeated-run tests can intentionally omit reset.
integer e2e_last_compute_launches;
integer e2e_last_postprocess_entries;
integer e2e_last_store_starts;
integer e2e_last_tile_entries;
integer e2e_last_rw_overlap_count;
integer e2e_last_compute_store_overlap_count;
integer e2e_last_pp_store_overlap_count;
// Activity overlaps are separate from the legacy FSM-busy overlap counters.
integer e2e_last_pp_store_active_cycles;
integer e2e_last_compute_store_active_cycles;
integer e2e_last_load_compute_store_active_cycles;
integer e2e_last_producer_wait_cycles;
integer e2e_last_distinct_store_contexts;
integer e2e_last_full_e2e_c2_tokens_checked;
integer e2e_last_full_e2e_psums_checked;
integer e2e_last_full_e2e_obuf_bytes_checked;
integer e2e_last_full_e2e_store_beats_checked;
// Actual E2E operand / arithmetic functional-coverage hits, reset per run.
integer e2e_last_int8_pos_extreme_hits;
integer e2e_last_int8_neg_extreme_hits;
integer e2e_last_weight_pos_extreme_hits;
integer e2e_last_weight_neg_extreme_hits;
integer e2e_last_pos_half_round_hits;
integer e2e_last_neg_half_round_hits;
integer e2e_last_pos_saturation_hits;
integer e2e_last_neg_saturation_hits;


integer e2e_last_full_obuf_wait_count;
integer e2e_last_input_load_entries;
integer e2e_last_weight_load_entries;
integer e2e_last_bias_load_entries;
integer e2e_last_input_load_dones;
integer e2e_last_weight_load_dones;
integer e2e_last_bias_load_dones;
integer e2e_last_load_compute_store_overlap_count;
integer e2e_last_ibuf_writes;
integer e2e_last_wbuf_writes;
integer e2e_last_bbuf_writes;
integer e2e_last_obuf_writes;
integer e2e_last_obuf_bank_switches;
logic [1:0] e2e_last_wbuf_write_set_mask;
logic [1:0] e2e_last_wbuf_read_set_mask;
logic [1:0] e2e_last_compute_set_mask;
logic [1:0] e2e_last_pp_bank_mask;
logic [1:0] e2e_last_store_bank_mask;
integer e2e_last_sequencer_accepted_reqs;
integer e2e_last_rvalid_gap_cycles;
integer e2e_last_stall_eligible_cycles;
integer e2e_last_stall_blocked_cycles;
// Gating samples are taken on EVERY active monitor cycle across all four
// configured channels; unlike traffic-weighted stalls these measure the
// requested random backpressure configuration actually applied.
integer e2e_last_bp_gate_samples;
integer e2e_last_bp_gate_blocked;
integer e2e_last_input_r_beats;
integer e2e_last_aw_bursts;
integer e2e_last_w_beats;
integer e2e_last_ar_stall_cycles;
integer e2e_last_r_stall_cycles;
integer e2e_last_aw_stall_cycles;
integer e2e_last_w_stall_cycles;
integer e2e_last_simultaneous_rw_stall_cycles;
integer e2e_last_c0_valid_cycles;
integer e2e_last_c1_valid_cycles;
integer e2e_last_c2_valid_cycles;
integer e2e_last_c3_valid_cycles;
integer e2e_last_c0_max_run;
integer e2e_last_c1_max_run;
integer e2e_last_c2_max_run;
integer e2e_last_c3_max_run;
logic signed [31:0] e2e_last_post_psum00;
logic [31:0] e2e_ibuf_entry_low [0:63];
logic [31:0] e2e_ibuf_entry_high [0:63];
logic [2:0] e2e_ibuf_entry_bank [0:63];
logic [5:0] e2e_ibuf_entry_addr [0:63];
integer e2e_ibuf_entry_count;
logic [7:0] e2e_first_wbuf_bank_we;
logic signed [7:0] e2e_first_wbuf_data [0:7];

task run_npu_observation_core(
    input integer cin_v, input integer cout_v,
    input integer oh_v, input integer ow_v,
    input integer kh_v, input integer kw_v,
    input integer stride_v, input integer pad_v,
    input integer pt_h, input integer pt_w,
    input integer rgb_v, input integer residency_v,
    input integer seed_v, input integer timing_seed_v, input integer random_stall_v,
    input string test_id,
    input integer reset_before_run_v,
    input integer finish_after_run_v,
    input integer observation_scope_v
);
    integer ih_v, iw_v, ic_blocks, oc_blocks;
    // New image-scale cases use disjoint extended DSRAM windows. All existing
    // V1-V8.26 runners retain their original base addresses and checks.
    integer e2e_input_base_v, e2e_weight_base_v;
    integer e2e_bias_base_v, e2e_output_base_v;
    bit large_e2e_case_v;
    integer icb, y, x, ic, ky, kx, ocb, ocl, oc, out_y, out_x;
    integer addr, sum_v, expected_v, bidx, lane;
    integer timeout_i, output_byte_addr, got_byte;
    integer tiles_h, tiles_w, p_tiles, expected_tiles;
    integer expected_ibuf_writes, expected_wbuf_writes, expected_input_r_beats;
    integer tile_y_i, tile_x_i, tile_h_i, tile_w_i, union_h_i, union_w_i;
    integer union_y_i, union_x_i, input_y_i, input_x_i, valid_spatial_i;
    integer residency_active_expected;
    integer tile_ordinal, store_ordinal, expected_ocb, expected_tile_index;
    integer expected_tile_oh, expected_tile_ow, expected_tile_h, expected_tile_w;
    integer remaining_oc, expected_oc_mask;
    integer expected_aw_addr, expected_aw_len;
    integer store_expected_aw_rows, store_aw_rows_seen;
    integer large_e2e_completed_store_tiles;
    integer prev_main_state;
    integer prev_out_state;
    integer stall_pct;
    integer deterministic_stall_count;
    integer c0_run, c1_run, c2_run, c3_run;
    // A post-NBA/negedge pipeline history: each valid moves one edge/stage.
    bit pipe_prev_c0, pipe_prev_c1, pipe_prev_c2, pipe_prev_clear;
    bit pipe_prev_c0_last, pipe_prev_c1_last, pipe_prev_c2_last;
    logic [2:0] pipe_prev_c0_ic;
    logic [1:0] pipe_prev_c0_batch;
    logic [7:0] pipe_prev_c0_pmask, pipe_prev_c0_ocmask;
    logic [2:0] pipe_prev_c1_ic;
    logic [1:0] pipe_prev_c1_batch;
    logic [7:0] pipe_prev_c1_pmask, pipe_prev_c1_ocmask;
    integer e2e_c2_req_ordinal, e2e_c3_req_ordinal;
    logic signed [31:0] e2e_psum_shadow [0:3][0:7][0:7];
    bit e2e_clear_prev;
    logic signed [7:0] e2e_c3_input, e2e_c3_weight;
    integer e2e_c3_global_p, e2e_c3_batch, e2e_c3_ic, e2e_c3_ky, e2e_c3_kx;
    integer e2e_c3_tile_ord, e2e_c3_ocb, e2e_c3_cb, e2e_c3_tile_y, e2e_c3_tile_x;
    integer e2e_c3_tile_h, e2e_c3_tile_w, e2e_c3_input_y, e2e_c3_input_x;
    integer e2e_wbuf_row_ordinal;
    integer e2e_wbuf_cb, e2e_wbuf_ocb;
    integer e2e_store_w_ordinal;
    // Capture W beats on the same posedge as the DSRAM receiver.
    // The existing negedge checker consumes this registered observation.
    bit e2e_aw_accepted, e2e_r_accepted;
    logic [31:0] e2e_awaddr_accepted;
    logic [15:0] e2e_awlen_accepted;
    logic [1:0] e2e_r_cmd_accepted;
    bit e2e_w_accepted;
    logic [31:0] e2e_wdata_accepted;
    logic [3:0] e2e_wstrb_accepted;
    bit e2e_wlast_accepted;
    integer e2e_expected_cb, e2e_expected_ocb, e2e_expected_tile;
    integer e2e_expected_p;
    integer e2e_expected_iy, e2e_expected_ix, e2e_expected_ic;
    integer e2e_expected_ky, e2e_expected_kx;
    integer e2e_expected_pbatch, e2e_expected_ic_lane;
    integer e2e_expected_tile_y, e2e_expected_tile_x;
    integer e2e_expected_local_h, e2e_expected_local_w;
    integer e2e_expected_oc, e2e_expected_sum, e2e_expected_bias;
    integer e2e_expected_byte, e2e_expected_word, e2e_expected_strb;
    integer e2e_expected_store_row, e2e_expected_store_col;
    integer e2e_store_ocb, e2e_store_tile_w;
    integer e2e_store_tile_y, e2e_store_tile_x;
    integer e2e_ibuf_half_ordinal;
    integer e2e_meta_row_ordinal, e2e_bbuf_ordinal;
    integer e2e_meta_expected_rows, e2e_meta_expected_count;
    integer e2e_meta_rows_checked;
    integer e2e_meta_prev_row, e2e_meta_prev_col, e2e_meta_bank;
    integer e2e_ibuf_bank_count [0:7];
    integer e2e_ibuf_union_h, e2e_ibuf_union_w;
    integer e2e_ibuf_union_y, e2e_ibuf_union_x;
    integer e2e_ibuf_entry_ordinal, e2e_ibuf_half;
    integer e2e_ibuf_expect_bank, e2e_ibuf_expect_addr;
    integer e2e_ibuf_input_y, e2e_ibuf_input_x, e2e_ibuf_icb;
    integer e2e_ibuf_tile_ord, e2e_ibuf_local_w, e2e_ibuf_local_h;
    integer e2e_ibuf_tile_y, e2e_ibuf_tile_x, e2e_ibuf_expect_word;
    integer e2e_c1_req_ordinal, e2e_c1_pbatch, e2e_c1_local_ic;
    integer e2e_c1_ky, e2e_c1_kx, e2e_c1_cb, e2e_c1_tile_ord;
    integer e2e_c1_ocb, e2e_c1_p, e2e_c1_global_ic;
    integer e2e_c1_tile_y, e2e_c1_tile_x;
    integer e2e_c1_tile_h, e2e_c1_tile_w;
    integer e2e_c1_iy, e2e_c1_ix, e2e_c1_expected_word;
    integer e2e_last_full_e2e_ibuf_halves_checked;
    integer e2e_last_full_e2e_wbuf_bytes_checked;

    integer e2e_store_last_ocb, e2e_store_last_tile_y, e2e_store_last_tile_x;
    bit e2e_store_seen_previous;
    logic [7:0] e2e_expected_weight_byte;

    integer ibuf_entry_index;
    integer seq_req_ordinal, seq_expected_batch, seq_expected_ic;
    integer seq_expected_kh, seq_expected_kw, seq_expected_mask;
    integer seq_active_p_count, seq_expected_total_reqs;
    integer pp_entry_ordinal, pp_active_p_count;
    integer stall_eligible_this_cycle, stall_blocked_this_cycle;
    integer detailed_seq_idx;
    integer detailed_seq_parse;
    bit detailed_seq_check;
    logic prev_input_load_start;
    logic prev_weight_load_start;
    logic prev_bias_load_start;
    logic prev_input_load_done, prev_weight_load_done, prev_bias_load_done;
    logic compute_done_hist1, compute_done_hist2;
    logic prev_c3_final_commit;
    logic deterministic_stall_active;
    logic deterministic_stall_done;
    logic store_ctx_active;
    logic store_bank_hold;
    logic prev_pp_bank_valid;
    logic prev_pp_bank;
    logic [15:0] store_oc_base_hold;
    logic [15:0] store_oh_hold, store_ow_hold, store_h_hold, store_w_hold;
    logic [7:0] store_mask_hold;
    logic signed [7:0] iv, wv;
    logic signed [31:0] requant_mul_v;
    logic [5:0] requant_shift_v;
    logic signed [31:0] bias_value_v;
    logic [31:0] stall_addr_hold, stall_data_hold;
    logic [15:0] stall_len_hold;
    logic [3:0] stall_strb_hold;
    logic stall_last_hold;
    bit observation_cutpoint_hit;
    bit v338_hold_wready;
    bit v338_released_on_next_pp;
    integer v338_w_stall_cycles;
begin
    large_e2e_case_v = (test_id == "V8.27" || test_id == "V8.28");
    e2e_input_base_v  = 32'h0000_1000;
    e2e_weight_base_v = 32'h0001_0000;
    e2e_bias_base_v   = 32'h0001_8000;
    e2e_output_base_v = 32'h0002_0000;
    if (large_e2e_case_v) begin
`ifndef TB_LARGE_E2E_MEM
        $fatal(1,"[TB][%s] Recompile with +define+TB_LARGE_E2E_MEM for 8 MiB DSRAM",test_id);
`endif
        e2e_weight_base_v = 32'h0008_0000;
        e2e_bias_base_v   = 32'h0010_0000;
        e2e_output_base_v = 32'h0012_0000;
    end
    observation_cutpoint_hit = 1'b0;
    // V3.38 only: hold the first Store's W channel until the next tile
    // independently reaches Postprocess. Do not force either DUT scheduler.
    v338_hold_wready = (test_id == "V3.38") && (observation_scope_v == 3);
    v338_released_on_next_pp = 1'b0;
    v338_w_stall_cycles = 0;
    if (reset_before_run_v != 0)
        tb_reset_clean();
    else begin
        release_all_stage_done();
        dsram_arready_enable = 1'b1;
        dsram_awready_enable = 1'b1;
        dsram_wready_enable = 1'b1;
        dsram_rvalid_enable = 1'b1;
        dsram_random_r_gaps = 1'b0;
        dsram_random_w_stalls = 1'b0;
        repeat (2) @(negedge clk);
        check_job_recycled_idle({test_id,".pre_run_recycled"});
    end

    if (large_e2e_case_v)
    $display(
        "[E2E_PROGRESS][%s] START H=%0d W=%0d Cin=%0d Cout=%0d K=%0dx%0d P_TILE=%0dx%0d at %0t",
        test_id, oh_v, ow_v, cin_v, cout_v,
        kh_v, kw_v, pt_h, pt_w, $time
    );

    tb_mem_clear();

    ih_v = (oh_v-1)*stride_v - 2*pad_v + kh_v;
    iw_v = (ow_v-1)*stride_v - 2*pad_v + kw_v;
    if (ih_v < 1) ih_v=1;
    if (iw_v < 1) iw_v=1;
    ic_blocks = (cin_v+7)/8;
    oc_blocks = (cout_v+7)/8;
    tiles_h = (oh_v + pt_h - 1) / pt_h;
    tiles_w = (ow_v + pt_w - 1) / pt_w;
    p_tiles = tiles_h * tiles_w;
    expected_tiles = p_tiles * oc_blocks;
    expected_ibuf_writes = 0;
    expected_input_r_beats = 0;
    e2e_meta_expected_rows = 0;
    large_e2e_completed_store_tiles = 0;

    if (large_e2e_case_v)
        $display(
            "[E2E_PROGRESS][%s] PLAN spatial_tiles=%0d oc_tiles=%0d total_store_tiles=%0d compute_launches=%0d at %0t",
            test_id, p_tiles, oc_blocks, expected_tiles,
            expected_tiles * ic_blocks, $time
        );

    for (tile_y_i=0; tile_y_i<oh_v; tile_y_i=tile_y_i+pt_h) begin
        tile_h_i = oh_v - tile_y_i;
        if (tile_h_i > pt_h) tile_h_i = pt_h;
        for (tile_x_i=0; tile_x_i<ow_v; tile_x_i=tile_x_i+pt_w) begin
            tile_w_i = ow_v - tile_x_i;
            if (tile_w_i > pt_w) tile_w_i = pt_w;
            union_h_i = (tile_h_i-1)*stride_v + kh_v;
            union_w_i = (tile_w_i-1)*stride_v + kw_v;
            expected_ibuf_writes = expected_ibuf_writes +
                                   2*union_h_i*union_w_i*ic_blocks;
            // V7 stores G1..G8 group boundaries, not every union row.
            // Group j starts at union row j*stride_v.  A final
            // partial group never requires a following boundary.
            e2e_meta_expected_rows += (((union_h_i-1)/stride_v) > 8
                                       ? 8 : ((union_h_i-1)/stride_v))*ic_blocks;
            valid_spatial_i = 0;
            for (union_y_i=0; union_y_i<union_h_i; union_y_i=union_y_i+1)
                for (union_x_i=0; union_x_i<union_w_i; union_x_i=union_x_i+1) begin
                    input_y_i = tile_y_i*stride_v - pad_v + union_y_i;
                    input_x_i = tile_x_i*stride_v - pad_v + union_x_i;
                    if ((input_y_i >= 0) && (input_y_i < ih_v) &&
                        (input_x_i >= 0) && (input_x_i < iw_v))
                        valid_spatial_i = valid_spatial_i + 1;
                end
            // Native mode consumes two 32-bit beats per valid 64-bit entry.
            expected_input_r_beats = expected_input_r_beats +
                                     2*valid_spatial_i*ic_blocks;
        end
    end
    expected_ibuf_writes = expected_ibuf_writes * oc_blocks;
    e2e_meta_expected_rows *= oc_blocks;
    expected_input_r_beats = expected_input_r_beats * oc_blocks;
    residency_active_expected = 0;
    if ((residency_v != 0) && ((((ic_blocks + 1) / 2) * 8 * kh_v * kw_v) <= 256))
        residency_active_expected = 1;

    if (large_e2e_case_v) begin : large_e2e_region_check
        integer input_bytes_v, weight_bytes_v, output_bytes_v;
        input_bytes_v = (rgb_v != 0) ? ih_v*iw_v*3 : ic_blocks*ih_v*iw_v*8;
        weight_bytes_v = oc_blocks*ic_blocks*8*kh_v*kw_v*8;
        output_bytes_v = oc_blocks*oh_v*ow_v*8;
        check1(e2e_input_base_v + input_bytes_v <= e2e_weight_base_v,
               1'b1,{test_id,".input_weight_regions_disjoint"});
        check1(e2e_weight_base_v + weight_bytes_v <= e2e_bias_base_v,
               1'b1,{test_id,".weight_bias_regions_disjoint"});
        check1(e2e_bias_base_v + cout_v*4 <= e2e_output_base_v,
               1'b1,{test_id,".bias_output_regions_disjoint"});
        check1(e2e_output_base_v + output_bytes_v <= (8*1024*1024),
               1'b1,{test_id,".output_within_large_dsram"});
    end

    // Input layout: [IC_BLOCK][H][W][8] (native), or [H][W][3] RGB.
    if (rgb_v != 0) begin
        for (y=0; y<ih_v; y=y+1)
            for (x=0; x<iw_v; x=x+1)
                for (ic=0; ic<3; ic=ic+1) begin
                    iv = tb_input_pattern(y,x,ic,seed_v);
                    tb_mem_write_byte(e2e_input_base_v + ((y*iw_v+x)*3) + ic, iv);
                end

    end else begin
        for (icb=0; icb<ic_blocks; icb=icb+1)
            for (y=0; y<ih_v; y=y+1)
                for (x=0; x<iw_v; x=x+1)
                    for (ic=0; ic<8; ic=ic+1) begin
                        iv = (icb*8+ic < cin_v) ?
                            tb_input_pattern(y,x,icb*8+ic,seed_v) : 8'sd0;
                        addr = e2e_input_base_v + (((icb*ih_v*iw_v + y*iw_v+x)*8) + ic);
                        tb_mem_write_byte(addr,iv);
                    end
    end

    // Weight layout: [OC_BLOCK][IC_BLOCK][IC][KH][KW][OC].
    for (ocb=0; ocb<oc_blocks; ocb=ocb+1)
        for (icb=0; icb<ic_blocks; icb=icb+1)
            for (ic=0; ic<8; ic=ic+1)
                for (ky=0; ky<kh_v; ky=ky+1)
                    for (kx=0; kx<kw_v; kx=kx+1)
                        for (ocl=0; ocl<8; ocl=ocl+1) begin
                            if ((icb*8+ic < cin_v) && (ocb*8+ocl < cout_v))
                                wv = tb_weight_pattern(icb*8+ic,ky,kx,ocb*8+ocl,seed_v);
                            else
                                wv = 0;
                            addr = e2e_weight_base_v +
                                (((((ocb*ic_blocks*8*kh_v*kw_v)
                                + (icb*8*kh_v*kw_v)
                                + (ic*kh_v*kw_v)
                                + (ky*kw_v) + kx)*8) + ocl));
                            tb_mem_write_byte(addr,wv);
                        end

    // Default E2E requant is identity. Reserved stress seed windows make
    // V8.17/V8.18 exercise the same real Bias/Requant datapath without
    // changing the public runner or creating phase-local arithmetic helpers.
    requant_mul_v = 32'sd1;
    requant_shift_v = 6'd0;
    if ((seed_v >= 1700) && (seed_v < 1800)) begin
        // V8.17: signed-extreme Bias and MUL. Shift 63 keeps the final value
        // observable instead of making every lane trivially saturate.
        requant_mul_v = (seed_v & 1) ? 32'sh8000_0001 : 32'sh7FFF_FFFF;
        requant_shift_v = 6'd63;
    end else if ((seed_v >= 1800) && (seed_v < 2000)) begin
        // V8.18: construct exact half-way values around the INT8 limits.
        // +: 127*127 + 191 = 16320; /128 = 127.5 -> 128 -> +127 sat.
        // -: 127*-128 - 192 = -16448; /128 = -128.5 -> -129 -> -128 sat.
        requant_mul_v = 32'sd1;
        requant_shift_v = 6'd7;
    end

    for (oc=0; oc<cout_v; oc=oc+1) begin
        bias_value_v = 32'sd0;
        if ((seed_v >= 1700) && (seed_v < 1800))
            bias_value_v = (oc & 1) ? 32'sh8000_0000 : 32'sh7FFF_FFFF;
        else if ((seed_v >= 1800) && (seed_v < 1900))
            bias_value_v = 32'sd191;
        else if ((seed_v >= 1900) && (seed_v < 2000))
            bias_value_v = -32'sd192;
        u_dsram_model.mem[(e2e_bias_base_v + oc*4)>>2] = bias_value_v;
    end

    mmio_write32(`NPU_REG_MODE, (residency_v ? 32'h1 : 32'h0) |
                 (rgb_v ? 32'h2 : 32'h0), 4'hF);
    mmio_write32(`NPU_REG_INPUT_BASE, e2e_input_base_v, 4'hF);
    mmio_write32(`NPU_REG_WEIGHT_BASE,e2e_weight_base_v, 4'hF);
    mmio_write32(`NPU_REG_BIAS_BASE,  e2e_bias_base_v, 4'hF);
    mmio_write32(`NPU_REG_OUTPUT_BASE,e2e_output_base_v, 4'hF);
    mmio_write32(`NPU_REG_INPUT_HW, {ih_v[15:0],iw_v[15:0]},4'hF);
    mmio_write32(`NPU_REG_INPUT_C, cin_v,4'hF);
    mmio_write32(`NPU_REG_OUTPUT_HW,{oh_v[15:0],ow_v[15:0]},4'hF);
    mmio_write32(`NPU_REG_OUTPUT_C,cout_v,4'hF);
    mmio_write32(`NPU_REG_KERNEL,{16'h0,kh_v[7:0],kw_v[7:0]},4'hF);
    mmio_write32(`NPU_REG_STRIDE,{16'h0,stride_v[7:0],stride_v[7:0]},4'hF);
    mmio_write32(`NPU_REG_PADDING,{16'h0,pad_v[7:0],pad_v[7:0]},4'hF);
    mmio_write32(`NPU_REG_P_TILE,{pt_h[15:0],pt_w[15:0]},4'hF);
    mmio_write32(`NPU_REG_REQUANT_MUL,requant_mul_v,4'hF);
    mmio_write32(`NPU_REG_REQUANT_SHIFT,{26'd0,requant_shift_v},4'hF);

    dsram_random_r_gaps = (random_stall_v == 1 || random_stall_v == 5);
    dsram_random_w_stalls = (random_stall_v == 1 || random_stall_v == 5);
    dsram_arready_enable = 1'b1;
    dsram_awready_enable = 1'b1;
    dsram_wready_enable = 1'b1;
    dsram_rvalid_enable = 1'b1;

    e2e_last_compute_launches = 0;
    e2e_last_postprocess_entries = 0;
    e2e_last_store_starts = 0;
    e2e_last_tile_entries = 0;
    e2e_last_rw_overlap_count = 0;
    e2e_last_compute_store_overlap_count = 0;
    e2e_last_pp_store_overlap_count = 0;
    e2e_last_pp_store_active_cycles = 0;
    e2e_last_compute_store_active_cycles = 0;
    e2e_last_load_compute_store_active_cycles = 0;
    e2e_last_producer_wait_cycles = 0;
    e2e_last_distinct_store_contexts = 0;
    e2e_last_full_e2e_c2_tokens_checked = 0;
    e2e_last_full_e2e_psums_checked = 0;
    e2e_last_full_e2e_obuf_bytes_checked = 0;
    e2e_last_full_e2e_store_beats_checked = 0;
    e2e_last_int8_pos_extreme_hits = 0;
    e2e_last_int8_neg_extreme_hits = 0;
    e2e_last_weight_pos_extreme_hits = 0;
    e2e_last_weight_neg_extreme_hits = 0;
    e2e_last_pos_half_round_hits = 0;
    e2e_last_neg_half_round_hits = 0;
    e2e_last_pos_saturation_hits = 0;
    e2e_last_neg_saturation_hits = 0;


    e2e_last_full_obuf_wait_count = 0;
    e2e_last_input_load_entries = 0;
    e2e_last_weight_load_entries = 0;
    e2e_last_bias_load_entries = 0;
    e2e_last_input_load_dones = 0;
    e2e_last_weight_load_dones = 0;
    e2e_last_bias_load_dones = 0;
    e2e_last_load_compute_store_overlap_count = 0;
    e2e_last_ibuf_writes = 0;
    e2e_last_wbuf_writes = 0;
    e2e_last_bbuf_writes = 0;
    e2e_last_obuf_writes = 0;
    e2e_last_obuf_bank_switches = 0;
    e2e_last_wbuf_write_set_mask = 2'b00;
    e2e_last_wbuf_read_set_mask = 2'b00;
    e2e_last_compute_set_mask = 2'b00;
    e2e_last_pp_bank_mask = 2'b00;
    e2e_last_store_bank_mask = 2'b00;
    e2e_last_sequencer_accepted_reqs = 0;
    e2e_last_rvalid_gap_cycles = 0;
    e2e_last_stall_eligible_cycles = 0;
    e2e_last_stall_blocked_cycles = 0;
    e2e_last_bp_gate_samples = 0;
    e2e_last_bp_gate_blocked = 0;
    seq_req_ordinal = 0;
    seq_active_p_count = 0;
    seq_expected_total_reqs = 0;
    pp_entry_ordinal = 0;
    pp_active_p_count = 0;
    e2e_last_input_r_beats = 0;
    e2e_last_aw_bursts = 0;
    e2e_last_w_beats = 0;
    e2e_last_ar_stall_cycles = 0;
    e2e_last_r_stall_cycles = 0;
    e2e_last_aw_stall_cycles = 0;
    e2e_last_w_stall_cycles = 0;
    e2e_last_simultaneous_rw_stall_cycles = 0;
    e2e_last_c0_valid_cycles = 0;
    e2e_last_c1_valid_cycles = 0;
    e2e_last_c2_valid_cycles = 0;
    e2e_last_c3_valid_cycles = 0;
    e2e_last_c0_max_run = 0;
    e2e_last_c1_max_run = 0;
    e2e_last_c2_max_run = 0;
    e2e_last_c3_max_run = 0;
    e2e_last_post_psum00 = 0;
    e2e_ibuf_entry_count = 0;
    e2e_first_wbuf_bank_we = 0;
    for (lane=0; lane<64; lane=lane+1) begin
        e2e_ibuf_entry_low[lane] = 0;
        e2e_ibuf_entry_high[lane] = 0;
        e2e_ibuf_entry_bank[lane] = 0;
        e2e_ibuf_entry_addr[lane] = 0;
    end
    for (lane=0; lane<8; lane=lane+1)
        e2e_first_wbuf_data[lane] = 0;
    c0_run = 0; c1_run = 0; c2_run = 0; c3_run = 0;
    prev_main_state = dut.u_npu_controller.main_state_q;
    prev_out_state = dut.u_npu_controller.out_state_q;
    prev_input_load_start = dut.input_load_start;
    prev_weight_load_start = dut.weight_load_start;
    prev_bias_load_start = dut.bias_load_start;
    prev_input_load_done = dut.input_load_done;
    prev_weight_load_done = dut.weight_load_done;
    prev_bias_load_done = dut.bias_load_done;
    compute_done_hist1 = 1'b0;
    compute_done_hist2 = 1'b0;
    prev_c3_final_commit = 1'b0;
    pipe_prev_c0 = 0; pipe_prev_c1 = 0; pipe_prev_c2 = 0;
    pipe_prev_clear = 0;
    pipe_prev_c0_last = 0; pipe_prev_c1_last = 0; pipe_prev_c2_last = 0;
    pipe_prev_c0_ic = '0; pipe_prev_c0_batch = '0;
    pipe_prev_c0_pmask = '0; pipe_prev_c0_ocmask = '0;
    pipe_prev_c1_ic = '0; pipe_prev_c1_batch = '0;
    pipe_prev_c1_pmask = '0; pipe_prev_c1_ocmask = '0;
    e2e_c2_req_ordinal = 0;
    e2e_c3_req_ordinal = 0;
    e2e_clear_prev = 0;
    for (integer b=0;b<4;b++)
        for (integer pp=0;pp<8;pp++)
            for (integer oo=0;oo<8;oo++)
                e2e_psum_shadow[b][pp][oo] = 32'sd0;
    e2e_wbuf_row_ordinal = 0;
    e2e_store_w_ordinal = 0;
    e2e_ibuf_half_ordinal = 0;
    e2e_meta_row_ordinal = 0;
    e2e_bbuf_ordinal = 0;
    e2e_meta_rows_checked = 0;
    e2e_c1_req_ordinal = 0;
    e2e_last_full_e2e_ibuf_halves_checked = 0;
    e2e_last_full_e2e_wbuf_bytes_checked = 0;
    for (integer bs=0; bs<8; bs++) e2e_ibuf_bank_count[bs]=0;

    e2e_store_seen_previous = 0;
    e2e_store_last_ocb = -1;
    e2e_store_last_tile_y = -1;
    e2e_store_last_tile_x = -1;

    deterministic_stall_active = 1'b0;
    deterministic_stall_done = 1'b0;
    deterministic_stall_count = 0;
    stall_addr_hold = '0;
    stall_data_hold = '0;
    stall_len_hold = '0;
    stall_strb_hold = '0;
    stall_last_hold = 1'b0;
    // Per-request Sequencer checking is enabled when the named testcase
    // targets P masking / batch order. All others retain protocol invariants.
    detailed_seq_idx = -1;
    detailed_seq_parse = $sscanf(test_id, "V4.%d", detailed_seq_idx);
    detailed_seq_check = (detailed_seq_parse == 1) &&
                         (detailed_seq_idx >= 26) &&
                         (detailed_seq_idx <= 35);
    if (test_id == "V3.10")
        detailed_seq_check = 1'b1;
    stall_pct = 0;
    if (random_stall_v == 8) stall_pct = 10;
    else if (random_stall_v == 9) stall_pct = 25;
    else if (random_stall_v == 10) stall_pct = 50;
    else if (random_stall_v == 11 || random_stall_v == 12) stall_pct = 75;
    store_ctx_active = 1'b0;
    store_bank_hold = 1'b0;
    prev_pp_bank_valid = 1'b0;
    prev_pp_bank = 1'b0;
    store_ordinal = 0;
    store_oc_base_hold = '0;
    store_oh_hold = '0;
    store_ow_hold = '0;
    store_h_hold = '0;
    store_w_hold = '0;
    store_mask_hold = '0;
    store_expected_aw_rows = 0;
    store_aw_rows_seen = 0;

    issue_start();

    // MMIO acceptance registers start_pulse in the Regfile. The Controller
    // samples that registered pulse on the following posedge; only after that
    // edge are BUSY, DONE-clear and run-context snapshot guaranteed to update.
    @(posedge clk);
    #1;

    check1(dut.npu_done,1'b0,{test_id,".done_cleared_on_start"});
    check1(dut.npu_busy,1'b1,{test_id,".busy_after_start"});
    check32(dut.run_requant_mul,requant_mul_v,{test_id,".requant_mul_snapshot"});
    check32({26'd0,dut.run_requant_shift},{26'd0,requant_shift_v},
            {test_id,".requant_shift_snapshot"});
    check1(dut.run_weight_residency_en,residency_active_expected[0],
           {test_id,".residency_capacity_decision"});

    if (v338_hold_wready) begin
        // Block W only. AW and all read traffic remain enabled, so the first
        // Store can be accepted and the next tile can Load/Compute normally.
        dsram_wready_enable = 1'b0;
    end

    // Deterministic stalls are injected from the monitor loop so structural
    // counters keep observing the whole job. AR is blocked from job start;
    // R/AW/W stalls trigger only once the corresponding channel becomes active.
    if (random_stall_v == 2) begin
        // Block AR immediately, but start the 30-cycle hold window only after
        // the DUT has actually presented a request.
        dsram_arready_enable = 1'b0;
    end else if (random_stall_v == 4) begin
        // Same policy for AW: prevent the first command from being accepted
        // before the deterministic stall monitor has captured its payload.
        dsram_awready_enable = 1'b0;
    end else if (random_stall_v == 7) begin
        // AW may proceed, but the first W beat is held until the W-stall
        // monitor has observed and captured its payload.
        dsram_wready_enable = 1'b0;
    end else if (random_stall_v == 6) begin
        // Reset in a seed-selected active phase so V8.26 covers Load,
        // Compute, Postprocess and Store rather than always resetting early.
        case (timing_seed_v & 3)
            0: wait (dut.u_npu_mem_engine.rd_state_q != 0);
            1: wait (dut.u_compute_sequencer.state_q != 0);
            2: wait (dut.u_requant_unit.state_q != 0);
            3: wait (dut.u_npu_mem_engine.wr_state_q != 0);
        endcase
        u_reset_driver.assert_reset(5);
        check_reset_image({test_id,".midrun_reset_asserted"});
        u_reset_driver.release_reset();
        repeat (3) @(negedge clk);
        check_job_recycled_idle({test_id,".midrun_reset_recovered"});
        if (finish_after_run_v != 0)
            finish_test(test_id);
        disable run_e2e_conv_core;
    end

    timeout_i = 0;
    while ((dut.npu_done !== 1'b1) &&
           (timeout_i < (large_e2e_case_v ? 200000000 : 200000))) begin
        // Capture DSRAM accepted transactions at the receiver's posedge.
        @(posedge clk);
        e2e_aw_accepted = (mem_awvalid && mem_awready);
        e2e_awaddr_accepted = mem_awaddr;
        e2e_awlen_accepted = mem_awlen;
        e2e_r_accepted = (mem_rvalid && mem_rready);
        e2e_r_cmd_accepted = dut.u_npu_mem_engine.rd_cmd_q;
        e2e_w_accepted = (mem_wvalid && mem_wready);
        e2e_wdata_accepted = mem_wdata;
        e2e_wstrb_accepted = mem_wstrb;
        e2e_wlast_accepted = mem_wlast;

        @(negedge clk);
        timeout_i = timeout_i + 1;

        // V3.38: require a real first Store to be outstanding before
        // releasing WREADY at the next tile's *own* postprocess_start.
        // The first tile's Postprocess has already ended by the time its
        // output Store becomes active. Thus this can only be a later tile.
        if (v338_hold_wready) begin
            check1(dsram_wready_enable,1'b0,
                   {test_id,".WREADY_held_until_next_PP"});
            if (mem_wvalid && !mem_wready)
                v338_w_stall_cycles = v338_w_stall_cycles + 1;

            if ((e2e_last_store_starts > 0) &&
                (dut.u_npu_mem_engine.wr_state_q != 0) &&
                dut.postprocess_start) begin
                // Check overlap *before* reopening WREADY. The write worker
                // is still occupied by the previous tile's Store.
                check1(dut.postprocess_obuf_bank != dut.output_store_bank,
                       1'b1,{test_id,".PP_Store_distinct_OBUF_banks"});
                v338_hold_wready = 1'b0;
                v338_released_on_next_pp = 1'b1;
                dsram_wready_enable = 1'b1;
                $display("[V3.38] next tile PP started with previous Store active; WREADY released after %0d stalled W cycles",
                         v338_w_stall_cycles);
            end
        end

        // Percentage-based pseudo-random backpressure used by V8.2-V8.5/V8.10/V8.20.
        if (stall_pct != 0) begin
            dsram_arready_enable = (((u_dsram_model.lfsr_q + timing_seed_v*3) % 100) >= stall_pct);
            dsram_awready_enable = (((u_dsram_model.lfsr_q + timing_seed_v*5 + 17) % 100) >= stall_pct);
            dsram_wready_enable  = (((u_dsram_model.lfsr_q + timing_seed_v*7 + 31) % 100) >= stall_pct);
            dsram_rvalid_enable  = (((u_dsram_model.lfsr_q + timing_seed_v*11 + 47) % 100) >= stall_pct);
        end

        if (stall_pct != 0) begin
            // Count ALL configured gates, not only cycles where the DUT
            // happened to present VALID. Data-side readiness affects when
            // transactions become eligible and would bias a traffic-only
            // percentage estimator. Read data gaps are counted here too.
            e2e_last_bp_gate_samples += 4;
            e2e_last_bp_gate_blocked +=
                (!dsram_arready_enable ? 1 : 0) +
                (!dsram_awready_enable ? 1 : 0) +
                (!dsram_wready_enable  ? 1 : 0) +
                (!dsram_rvalid_enable ? 1 : 0);
        end

        if ((random_stall_v == 2) && !deterministic_stall_active && !deterministic_stall_done && mem_arvalid) begin
            stall_addr_hold = mem_araddr;
            stall_len_hold = mem_arlen;
            deterministic_stall_active = 1'b1;
            deterministic_stall_count = 30;
        end
        if ((random_stall_v == 3) && !deterministic_stall_active && !deterministic_stall_done && mem_rvalid) begin
            dsram_rvalid_enable = 1'b0;
            deterministic_stall_active = 1'b1;
            deterministic_stall_count = 30;
        end
        if ((random_stall_v == 4) && !deterministic_stall_active && !deterministic_stall_done && mem_awvalid) begin
            stall_addr_hold = mem_awaddr;
            stall_len_hold = mem_awlen;
            dsram_awready_enable = 1'b0;
            deterministic_stall_active = 1'b1;
            deterministic_stall_count = 30;
        end
        if ((random_stall_v == 7) && !deterministic_stall_active && !deterministic_stall_done && mem_wvalid) begin
            stall_data_hold = mem_wdata;
            stall_strb_hold = mem_wstrb;
            stall_last_hold = mem_wlast;
            dsram_wready_enable = 1'b0;
            deterministic_stall_active = 1'b1;
            deterministic_stall_count = 60;
        end
        if (deterministic_stall_active) begin
            if (random_stall_v == 3) begin
                check1(dsram_rvalid_enable,1'b0,
                       {test_id,".R_gap_injection_held"});
                // Count *observed* absent R beats while an outstanding read
                // is still in progress. Merely driving the enable low is
                // not sufficient to prove the requested gap happened.
                if (dut.u_npu_mem_engine.rd_state_q != 0 && !mem_rvalid)
                    e2e_last_rvalid_gap_cycles = e2e_last_rvalid_gap_cycles + 1;
            end
            if (random_stall_v == 2) begin
                check1(mem_arvalid,1'b1,{test_id,".ARVALID_held_during_long_stall"});
                check32(mem_araddr,stall_addr_hold,{test_id,".ARADDR_held_during_long_stall"});
                check32({16'd0,mem_arlen},{16'd0,stall_len_hold},{test_id,".ARLEN_held_during_long_stall"});
            end else if (random_stall_v == 4) begin
                check1(mem_awvalid,1'b1,{test_id,".AWVALID_held_during_long_stall"});
                check32(mem_awaddr,stall_addr_hold,{test_id,".AWADDR_held_during_long_stall"});
                check32({16'd0,mem_awlen},{16'd0,stall_len_hold},{test_id,".AWLEN_held_during_long_stall"});
            end else if (random_stall_v == 7) begin
                check1(mem_wvalid,1'b1,{test_id,".WVALID_held_during_long_stall"});
                check32(mem_wdata,stall_data_hold,{test_id,".WDATA_held_during_long_stall"});
                check32({28'd0,mem_wstrb},{28'd0,stall_strb_hold},{test_id,".WSTRB_held_during_long_stall"});
                check1(mem_wlast,stall_last_hold,{test_id,".WLAST_held_during_long_stall"});
            end
            deterministic_stall_count = deterministic_stall_count - 1;
            if (deterministic_stall_count <= 0) begin
                dsram_arready_enable = 1'b1;
                dsram_awready_enable = 1'b1;
                dsram_wready_enable = 1'b1;
                dsram_rvalid_enable = 1'b1;
                deterministic_stall_active = 1'b0;
                deterministic_stall_done = 1'b1;
            end
        end

        // Count only request/data channels with active traffic. These are
        // traffic-weighted stall ratios, NOT raw PRNG configuration ratios.
        stall_eligible_this_cycle = (mem_arvalid ? 1 : 0) +
                                    (mem_awvalid ? 1 : 0) +
                                    (mem_wvalid ? 1 : 0);
        stall_blocked_this_cycle = (mem_arvalid && !mem_arready ? 1 : 0) +
                                   (mem_awvalid && !mem_awready ? 1 : 0) +
                                   (mem_wvalid && !mem_wready ? 1 : 0);
        e2e_last_stall_eligible_cycles += stall_eligible_this_cycle;
        e2e_last_stall_blocked_cycles += stall_blocked_this_cycle;

        if (mem_arvalid && !mem_arready) e2e_last_ar_stall_cycles = e2e_last_ar_stall_cycles + 1;
        if (mem_rvalid && !mem_rready) e2e_last_r_stall_cycles = e2e_last_r_stall_cycles + 1;
        if (mem_awvalid && !mem_awready) e2e_last_aw_stall_cycles = e2e_last_aw_stall_cycles + 1;
        if (mem_wvalid && !mem_wready) e2e_last_w_stall_cycles = e2e_last_w_stall_cycles + 1;
        if (((mem_arvalid && !mem_arready) || (mem_rvalid && !mem_rready)) &&
            ((mem_awvalid && !mem_awready) || (mem_wvalid && !mem_wready)))
            e2e_last_simultaneous_rw_stall_cycles = e2e_last_simultaneous_rw_stall_cycles + 1;

        // Direct stage observability for the C0-C3 pipeline.  A completion
        // while C0 or C1 is still active is architecturally early.
        if (dut.c0_valid) begin
            e2e_last_c0_valid_cycles = e2e_last_c0_valid_cycles + 1;
            c0_run = c0_run + 1;
            if (c0_run > e2e_last_c0_max_run) e2e_last_c0_max_run = c0_run;
            check1(dut.compute_done,1'b0,{test_id,".compute_not_done_during_C0"});
        end else c0_run = 0;
        if (dut.c1_valid) begin
            e2e_last_c1_valid_cycles = e2e_last_c1_valid_cycles + 1;
            c1_run = c1_run + 1;
            if (c1_run > e2e_last_c1_max_run) e2e_last_c1_max_run = c1_run;
            check1(dut.compute_done,1'b0,{test_id,".compute_not_done_during_C1"});
        end else c1_run = 0;
        if (dut.c2_valid) begin
            e2e_last_c2_valid_cycles = e2e_last_c2_valid_cycles + 1;
            if ((test_id == "V4.36" || test_id == "V4.37") && dut.c2_last)
                check1(dut.compute_done,1'b0,
                       {test_id,".C2_last_does_not_finish_compute"});
            c2_run = c2_run + 1;
            if (c2_run > e2e_last_c2_max_run) e2e_last_c2_max_run = c2_run;
        end else c2_run = 0;
        if (dut.c3_commit_valid) begin
            e2e_last_c3_valid_cycles = e2e_last_c3_valid_cycles + 1;
            c3_run = c3_run + 1;
            if (c3_run > e2e_last_c3_max_run) e2e_last_c3_max_run = c3_run;
        end else c3_run = 0;

        // PIPELINE TOKEN CHECKER. These are stable post-NBA observations at
        // successive negedges; no force, no dependency on final Store.
        if ((test_id == "V4.36") || (test_id == "V4.37") ||
            (test_id == "V4.40") || (observation_scope_v == 0)) begin
            check1(dut.c1_valid,pipe_prev_c0,
                   {test_id,".PIPE.C0_to_C1_valid"});
            check1(dut.c2_valid,pipe_prev_c1,
                   {test_id,".PIPE.C1_to_C2_valid"});
            check1(dut.c3_commit_valid,(pipe_prev_c2 && !pipe_prev_clear),
                   {test_id,".PIPE.C2_to_C3_valid"});
            if (dut.c1_valid) begin
                check32({29'd0,dut.c1_ic_idx},{29'd0,pipe_prev_c0_ic},
                        {test_id,".PIPE.C1_IC_context"});
                check32({30'd0,dut.c1_p_batch_idx},{30'd0,pipe_prev_c0_batch},
                        {test_id,".PIPE.C1_batch_context"});
                check32({24'd0,dut.c1_p_valid_mask},{24'd0,pipe_prev_c0_pmask},
                        {test_id,".PIPE.C1_Pmask_context"});
                check32({24'd0,dut.c1_oc_valid_mask},{24'd0,pipe_prev_c0_ocmask},
                        {test_id,".PIPE.C1_OCmask_context"});
                check1(dut.c1_last,pipe_prev_c0_last,{test_id,".PIPE.C1_last"});
            end
            if (dut.c2_valid) begin
                check32({30'd0,dut.c2_p_batch_idx},{30'd0,pipe_prev_c1_batch},
                        {test_id,".PIPE.C2_batch_context"});
                check32({24'd0,dut.c2_p_valid_mask},{24'd0,pipe_prev_c1_pmask},
                        {test_id,".PIPE.C2_Pmask_context"});
                check32({24'd0,dut.c2_oc_valid_mask},{24'd0,pipe_prev_c1_ocmask},
                        {test_id,".PIPE.C2_OCmask_context"});
                check1(dut.c2_last,pipe_prev_c1_last,{test_id,".PIPE.C2_last"});
            end
            if (dut.c3_commit_valid)
                check1(dut.c3_last_commit,pipe_prev_c2_last,
                       {test_id,".PIPE.C3_last"});
            pipe_prev_c0 = dut.c0_valid;
            pipe_prev_c1 = dut.c1_valid;
            pipe_prev_c2 = dut.c2_valid;
            pipe_prev_clear = dut.psum_clear_start;
            pipe_prev_c0_last = dut.c0_last;
            pipe_prev_c1_last = dut.c1_last;
            pipe_prev_c2_last = dut.c2_last;
            if (dut.c0_valid) begin
                pipe_prev_c0_ic = dut.c0_ic_idx;
                pipe_prev_c0_batch = dut.c0_p_batch_idx;
                pipe_prev_c0_pmask = dut.c0_p_valid_mask;
                pipe_prev_c0_ocmask = dut.c0_oc_valid_mask;
            end
            if (dut.c1_valid) begin
                pipe_prev_c1_ic = dut.c1_ic_idx;
                pipe_prev_c1_batch = dut.c1_p_batch_idx;
                pipe_prev_c1_pmask = dut.c1_p_valid_mask;
                pipe_prev_c1_ocmask = dut.c1_oc_valid_mask;
            end
        end

        // V4.40's stage token counts/max-runs are checked by the testcase.
        // Each active C2 operand uses a distinct independent IC/P/OC value.
        if (test_id == "V4.40" && dut.c0_valid) begin
            check1(e2e_last_c0_valid_cycles <= 8,1'b1,
                   {test_id,".PIPE.no_extra_C0_token"});
            check32({29'd0,dut.c0_ic_idx},e2e_last_c0_valid_cycles-1,
                    {test_id,".PIPE.C0_IC_sequence"});
            check1(dut.c0_last,(e2e_last_c0_valid_cycles == 8),
                   {test_id,".PIPE.C0_last_only_on_final"});
            check32({24'd0,dut.c0_p_valid_mask},32'hFF,
                    {test_id,".PIPE.C0_full_Pmask"});
            check32({24'd0,dut.c0_oc_valid_mask},32'hFF,
                    {test_id,".PIPE.C0_full_OCmask"});
        end
        if (test_id == "V4.40" && dut.c2_valid) begin
            for (integer pchk=0; pchk<8; pchk++)
                check32({24'd0,dut.c2_input[pchk]},
                        {24'd0,tb_input_pattern(0,pchk,
                            e2e_last_c2_valid_cycles-1,9040)},
                        $sformatf("%s.PIPE.C2_input_ic%0d_p%0d",
                            test_id,e2e_last_c2_valid_cycles-1,pchk));
            for (integer ochk=0; ochk<8; ochk++)
                check32({24'd0,dut.c2_weight[ochk]},
                        {24'd0,tb_weight_pattern(e2e_last_c2_valid_cycles-1,
                            0,0,ochk,9040)},
                        $sformatf("%s.PIPE.C2_weight_ic%0d_oc%0d",
                            test_id,e2e_last_c2_valid_cycles-1,ochk));
        end

        // C3 MAC commit: compare the *actual PE accumulator register* to
        // an independent per-(P batch, PE row, OC) rolling INT32 model.
        // The monitor samples at negedge, after the commit posedge/NBA.
        // A sampled PSUM clear takes effect at the following posedge.
        if (observation_scope_v == 0) begin
            if (e2e_clear_prev) begin
                for (integer bb=0;bb<4;bb++)
                    for (integer pp=0;pp<8;pp++)
                        for (integer oo=0;oo<8;oo++) begin
                            e2e_psum_shadow[bb][pp][oo] = 32'sd0;
                            check32(e2e_pe_psum_probe[bb][pp][oo],32'd0,
                                $sformatf("%s.DATA.PSUM_CLEAR.b%0d.p%0d.oc%0d",
                                          test_id,bb,pp,oo));
                        end
            end
            if (dut.c3_commit_valid) begin
                e2e_c3_cb = (e2e_last_compute_launches-1)%ic_blocks;
                e2e_c3_tile_ord = (e2e_last_compute_launches-1)/ic_blocks;
                e2e_c3_ocb = e2e_c3_tile_ord/p_tiles;
                e2e_c3_tile_ord = e2e_c3_tile_ord%p_tiles;
                e2e_c3_tile_y = (e2e_c3_tile_ord/tiles_w)*pt_h;
                e2e_c3_tile_x = (e2e_c3_tile_ord%tiles_w)*pt_w;
                e2e_c3_tile_h = oh_v-e2e_c3_tile_y;
                if (e2e_c3_tile_h>pt_h) e2e_c3_tile_h=pt_h;
                e2e_c3_tile_w = ow_v-e2e_c3_tile_x;
                if (e2e_c3_tile_w>pt_w) e2e_c3_tile_w=pt_w;
                e2e_c3_batch = e2e_c3_req_ordinal/(8*kh_v*kw_v);
                e2e_c3_ic = e2e_c3_cb*8+
                    (e2e_c3_req_ordinal/(kh_v*kw_v))%8;
                e2e_c3_ky = (e2e_c3_req_ordinal/kw_v)%kh_v;
                e2e_c3_kx = e2e_c3_req_ordinal%kw_v;
                check1(e2e_c3_batch<4,1'b1,
                       {test_id,".DATA.C3_batch_in_range"});
                if (e2e_c3_batch<4) begin
                    for (integer pp=0;pp<8;pp++) begin
                        e2e_c3_global_p = e2e_c3_batch*8+pp;
                        e2e_c3_input = 0;
                        if (e2e_c3_global_p<e2e_c3_tile_h*e2e_c3_tile_w &&
                            e2e_c3_ic<cin_v) begin
                            e2e_c3_input_y =
                                (e2e_c3_tile_y + e2e_c3_global_p/e2e_c3_tile_w)*
                                stride_v-pad_v+e2e_c3_ky;
                            e2e_c3_input_x =
                                (e2e_c3_tile_x + e2e_c3_global_p%e2e_c3_tile_w)*
                                stride_v-pad_v+e2e_c3_kx;
                            if (e2e_c3_input_y>=0 && e2e_c3_input_y<ih_v &&
                                e2e_c3_input_x>=0 && e2e_c3_input_x<iw_v)
                                e2e_c3_input = tb_input_pattern(
                                    e2e_c3_input_y,e2e_c3_input_x,e2e_c3_ic,seed_v);
                        end
                        for (integer oo=0;oo<8;oo++) begin
                            // Inactive IC/P/OC lanes must leave the accumulator
                            // unchanged; compare those lanes too.
                            if (e2e_c3_global_p<e2e_c3_tile_h*e2e_c3_tile_w &&
                                e2e_c3_ic<cin_v && e2e_c3_ocb*8+oo<cout_v) begin
                                e2e_c3_weight = tb_weight_pattern(e2e_c3_ic,
                                    e2e_c3_ky,e2e_c3_kx,e2e_c3_ocb*8+oo,seed_v);
                                e2e_psum_shadow[e2e_c3_batch][pp][oo] +=
                                    $signed(e2e_c3_input)*$signed(e2e_c3_weight);
                            end
                            check32(e2e_pe_psum_probe[e2e_c3_batch][pp][oo],
                                    e2e_psum_shadow[e2e_c3_batch][pp][oo],
                                $sformatf("%s.DATA.C3_PSUM.cb%0d.ic%0d.ky%0d.kx%0d.b%0d.p%0d.oc%0d",
                                    test_id,e2e_c3_cb,e2e_c3_ic,
                                    e2e_c3_ky,e2e_c3_kx,e2e_c3_batch,pp,oo));
                        end
                    end
                end
                e2e_c3_req_ordinal++;
            end
            e2e_clear_prev = dut.psum_clear_start;
        end

        // FULL E2E C1 SRAM-return scoreboard. Compute the expected
        // 32-bit physical IBUF word and 8-bit WBUF bytes from original
        // DSRAM patterns. Read-data comparison happens one stage before C2.
        if (observation_scope_v == 0 && dut.c1_valid) begin
            e2e_c1_cb = (e2e_last_compute_launches-1)%ic_blocks;
            e2e_c1_tile_ord = (e2e_last_compute_launches-1)/ic_blocks;
            e2e_c1_ocb = e2e_c1_tile_ord/p_tiles;
            e2e_c1_tile_ord = e2e_c1_tile_ord%p_tiles;
            e2e_c1_tile_y = (e2e_c1_tile_ord/tiles_w)*pt_h;
            e2e_c1_tile_x = (e2e_c1_tile_ord%tiles_w)*pt_w;
            e2e_c1_tile_h = oh_v-e2e_c1_tile_y;
            if (e2e_c1_tile_h>pt_h) e2e_c1_tile_h=pt_h;
            e2e_c1_tile_w = ow_v-e2e_c1_tile_x;
            if (e2e_c1_tile_w>pt_w) e2e_c1_tile_w=pt_w;
            e2e_c1_pbatch = e2e_c1_req_ordinal/(8*kh_v*kw_v);
            e2e_c1_local_ic = (e2e_c1_req_ordinal/(kh_v*kw_v))%8;
            e2e_c1_ky = (e2e_c1_req_ordinal/kw_v)%kh_v;
            e2e_c1_kx = e2e_c1_req_ordinal%kw_v;
            e2e_c1_global_ic = e2e_c1_cb*8+e2e_c1_local_ic;
            for (integer pc=0; pc<8; pc++) begin
                e2e_c1_p = e2e_c1_pbatch*8+pc;
                if (e2e_c1_p<e2e_c1_tile_h*e2e_c1_tile_w &&
                    e2e_c1_global_ic<cin_v) begin
                    e2e_c1_iy = (e2e_c1_tile_y+e2e_c1_p/e2e_c1_tile_w)*stride_v-pad_v+e2e_c1_ky;
                    e2e_c1_ix = (e2e_c1_tile_x+e2e_c1_p%e2e_c1_tile_w)*stride_v-pad_v+e2e_c1_kx;
                    e2e_c1_expected_word = 0;
                    for (integer bb=0; bb<4; bb++) begin
                        e2e_expected_ic = e2e_c1_cb*8+(e2e_c1_local_ic/4)*4+bb;
                        e2e_expected_byte = 0;
                        if (e2e_expected_ic<cin_v &&
                            e2e_c1_iy>=0 && e2e_c1_iy<ih_v &&
                            e2e_c1_ix>=0 && e2e_c1_ix<iw_v)
                            e2e_expected_byte = tb_input_pattern(
                                e2e_c1_iy,e2e_c1_ix,e2e_expected_ic,seed_v);
                        e2e_c1_expected_word |= (e2e_expected_byte&255)<<(bb*8);
                    end
                    e2e_ibuf_expect_bank =
                        (((e2e_c1_p/e2e_c1_tile_w)*stride_v+e2e_c1_ky)/stride_v *
                         e2e_c1_tile_w +
                         ((e2e_c1_p%e2e_c1_tile_w)*stride_v+e2e_c1_kx)/stride_v) % 8;
                    check32({29'd0,dut.c1_lane_to_bank[pc]},e2e_ibuf_expect_bank,
                            $sformatf("%s.DATA.C1_bank.p%0d",test_id,e2e_c1_p));
                    check32(dut.c1_ibuf_data[e2e_ibuf_expect_bank],
                            e2e_c1_expected_word,
                            $sformatf("%s.DATA.C1_IBUF.cb%0d.ic%0d.p%0d",
                                test_id,e2e_c1_cb,e2e_c1_global_ic,e2e_c1_p));
                end
            end
            for (integer ocx=0; ocx<8; ocx++) begin
                e2e_expected_oc = e2e_c1_ocb*8+ocx;
                if (e2e_c1_global_ic<cin_v && e2e_expected_oc<cout_v) begin
                    e2e_expected_weight_byte = tb_weight_pattern(e2e_c1_global_ic,
                        e2e_c1_ky,e2e_c1_kx,e2e_expected_oc,seed_v);
                    check32({24'd0,dut.c1_wbuf_data[ocx]},
                            {24'd0,e2e_expected_weight_byte},
                            $sformatf("%s.DATA.C1_WBUF.cb%0d.ic%0d.oc%0d",
                                test_id,e2e_c1_cb,e2e_c1_global_ic,e2e_expected_oc));
                end
            end
            e2e_c1_req_ordinal++;
        end

        // FULL E2E: each C2 operand is checked against independently
        // generated Input/Weight patterns, not against DUT SRAM write data.
        // C2 token ordinal is per Compute launch (IC/KH/KW/P batch order).
        if ((observation_scope_v == 0) && dut.c2_valid) begin
            e2e_expected_cb = (e2e_last_compute_launches - 1) % ic_blocks;
            e2e_expected_tile = (e2e_last_compute_launches - 1) / ic_blocks;
            e2e_expected_ocb = e2e_expected_tile / p_tiles;
            e2e_expected_tile = e2e_expected_tile % p_tiles;
            e2e_expected_tile_y = (e2e_expected_tile / tiles_w) * pt_h;
            e2e_expected_tile_x = (e2e_expected_tile % tiles_w) * pt_w;
            e2e_expected_local_h = oh_v - e2e_expected_tile_y;
            if (e2e_expected_local_h > pt_h) e2e_expected_local_h = pt_h;
            e2e_expected_local_w = ow_v - e2e_expected_tile_x;
            if (e2e_expected_local_w > pt_w) e2e_expected_local_w = pt_w;
            e2e_expected_pbatch = e2e_c2_req_ordinal / (8*kh_v*kw_v);
            e2e_expected_ic_lane = (e2e_c2_req_ordinal/(kh_v*kw_v)) % 8;
            e2e_expected_ky = (e2e_c2_req_ordinal/kw_v) % kh_v;
            e2e_expected_kx = e2e_c2_req_ordinal % kw_v;
            e2e_expected_ic = e2e_expected_cb*8 + e2e_expected_ic_lane;
            check32({30'd0,dut.c2_p_batch_idx},e2e_expected_pbatch,
                    {test_id,".DATA.C2_batch"});
            for (integer pc=0; pc<8; pc++) begin
                e2e_expected_p = e2e_expected_pbatch*8 + pc;
                if (e2e_expected_p < e2e_expected_local_h*e2e_expected_local_w &&
                    e2e_expected_ic < cin_v) begin
                    e2e_expected_iy = (e2e_expected_tile_y +
                        e2e_expected_p/e2e_expected_local_w)*stride_v - pad_v + e2e_expected_ky;
                    e2e_expected_ix = (e2e_expected_tile_x +
                        e2e_expected_p%e2e_expected_local_w)*stride_v - pad_v + e2e_expected_kx;
                    e2e_expected_byte = 0;
                    if (e2e_expected_iy >= 0 && e2e_expected_iy < ih_v &&
                        e2e_expected_ix >= 0 && e2e_expected_ix < iw_v)
                        e2e_expected_byte = tb_input_pattern(e2e_expected_iy,
                            e2e_expected_ix,e2e_expected_ic,seed_v);
                    if (seed_v>=1700 && seed_v<1800) begin
                        if (e2e_expected_byte[7:0] == 8'h7F)
                            e2e_last_int8_pos_extreme_hits++;
                        if (e2e_expected_byte[7:0] == 8'h80)
                            e2e_last_int8_neg_extreme_hits++;
                    end
                    check32({24'd0,dut.c2_input[pc]},
                            {24'd0,e2e_expected_byte[7:0]},
                            $sformatf("%s.DATA.C2_INPUT.cb%0d.ic%0d.ky%0d.kx%0d.p%0d",
                                test_id,e2e_expected_cb,e2e_expected_ic,
                                e2e_expected_ky,e2e_expected_kx,e2e_expected_p));
                end
            end
            for (integer ocx=0; ocx<8; ocx++) begin
                e2e_expected_oc = e2e_expected_ocb*8 + ocx;
                if ((e2e_expected_ic < cin_v) && (e2e_expected_oc < cout_v)) begin
                    e2e_expected_weight_byte = tb_weight_pattern(e2e_expected_ic,
                        e2e_expected_ky,e2e_expected_kx,e2e_expected_oc,seed_v);
                    if (seed_v>=1700 && seed_v<1800) begin
                        if (e2e_expected_weight_byte == 8'h7F)
                            e2e_last_weight_pos_extreme_hits++;
                        if (e2e_expected_weight_byte == 8'h80)
                            e2e_last_weight_neg_extreme_hits++;
                    end
                    check32({24'd0,dut.c2_weight[ocx]},
                            {24'd0,e2e_expected_weight_byte},
                            $sformatf("%s.DATA.C2_WEIGHT.cb%0d.ic%0d.ky%0d.kx%0d.oc%0d",
                                test_id,e2e_expected_cb,e2e_expected_ic,
                                e2e_expected_ky,e2e_expected_kx,e2e_expected_oc));
                end
            end
            e2e_c2_req_ordinal++;
            e2e_last_full_e2e_c2_tokens_checked++;
        end

        // FULL E2E IBUF load scoreboard. Derive physical bank/row and
        // data directly from the independent (tile,union,IC,half) ordinal.
        // No DUT address/counter is used as the expected address.
        if (observation_scope_v == 0 && dut.ibuf_we) begin
            e2e_ibuf_tile_ord = (e2e_last_input_load_entries-1)/ic_blocks;
            e2e_ibuf_icb = (e2e_last_input_load_entries-1)%ic_blocks;
            e2e_ibuf_tile_ord = e2e_ibuf_tile_ord % p_tiles;
            e2e_ibuf_tile_y = (e2e_ibuf_tile_ord/tiles_w)*pt_h;
            e2e_ibuf_tile_x = (e2e_ibuf_tile_ord%tiles_w)*pt_w;
            e2e_ibuf_local_h = oh_v-e2e_ibuf_tile_y;
            if (e2e_ibuf_local_h>pt_h) e2e_ibuf_local_h=pt_h;
            e2e_ibuf_local_w = ow_v-e2e_ibuf_tile_x;
            if (e2e_ibuf_local_w>pt_w) e2e_ibuf_local_w=pt_w;
            e2e_ibuf_union_h = (e2e_ibuf_local_h-1)*stride_v+kh_v;
            e2e_ibuf_union_w = (e2e_ibuf_local_w-1)*stride_v+kw_v;
            e2e_ibuf_entry_ordinal = e2e_ibuf_half_ordinal/2;
            e2e_ibuf_half = e2e_ibuf_half_ordinal%2;
            e2e_ibuf_union_y = e2e_ibuf_entry_ordinal/e2e_ibuf_union_w;
            e2e_ibuf_union_x = e2e_ibuf_entry_ordinal%e2e_ibuf_union_w;
            e2e_ibuf_expect_bank = ((e2e_ibuf_union_y/stride_v)*
                e2e_ibuf_local_w + e2e_ibuf_union_x/stride_v)%8;
            e2e_ibuf_expect_addr = e2e_ibuf_bank_count[e2e_ibuf_expect_bank]*2+
                                    e2e_ibuf_half;
            e2e_ibuf_input_y = e2e_ibuf_tile_y*stride_v-pad_v+e2e_ibuf_union_y;
            e2e_ibuf_input_x = e2e_ibuf_tile_x*stride_v-pad_v+e2e_ibuf_union_x;
            e2e_ibuf_expect_word = 0;
            for (integer bb=0; bb<4; bb++) begin
                e2e_expected_ic = e2e_ibuf_icb*8 + e2e_ibuf_half*4 + bb;
                e2e_expected_byte = 0;
                if (e2e_expected_ic < cin_v &&
                    e2e_ibuf_input_y>=0 && e2e_ibuf_input_y<ih_v &&
                    e2e_ibuf_input_x>=0 && e2e_ibuf_input_x<iw_v)
                    e2e_expected_byte = tb_input_pattern(e2e_ibuf_input_y,
                        e2e_ibuf_input_x,e2e_expected_ic,seed_v);
                e2e_ibuf_expect_word |= (e2e_expected_byte&255) << (8*bb);
            end
            check32({29'd0,dut.load_ibuf_dst_bank},e2e_ibuf_expect_bank,
                $sformatf("%s.DATA.IBUF_bank.entry%0d",test_id,e2e_ibuf_entry_ordinal));
            check32({26'd0,dut.ibuf_waddr},e2e_ibuf_expect_addr,
                $sformatf("%s.DATA.IBUF_addr.entry%0d.half%0d",test_id,
                    e2e_ibuf_entry_ordinal,e2e_ibuf_half));
            check32(dut.ibuf_wdata,e2e_ibuf_expect_word,
                $sformatf("%s.DATA.IBUF_data.tile%0d.cb%0d.union(%0d,%0d).half%0d",
                    test_id,e2e_ibuf_tile_ord,e2e_ibuf_icb,
                    e2e_ibuf_union_y,e2e_ibuf_union_x,e2e_ibuf_half));
            if (e2e_ibuf_half != 0)
                e2e_ibuf_bank_count[e2e_ibuf_expect_bank]++;
            e2e_ibuf_half_ordinal++;
            e2e_last_full_e2e_ibuf_halves_checked++;
        end

        if (dut.ibuf_we) begin
            e2e_last_ibuf_writes = e2e_last_ibuf_writes + 1;
            ibuf_entry_index = (e2e_last_ibuf_writes-1) >> 1;
            if (ibuf_entry_index < 64) begin
                if ((e2e_last_ibuf_writes & 1) == 1) begin
                    e2e_ibuf_entry_low[ibuf_entry_index] = dut.ibuf_wdata;
                    e2e_ibuf_entry_bank[ibuf_entry_index] = dut.load_ibuf_dst_bank;
                    e2e_ibuf_entry_addr[ibuf_entry_index] = dut.ibuf_waddr;

                    // A logical 64-bit entry is stored at two physical
                    // 32-bit addresses: low half at {row,1'b0}.
                    check1(dut.ibuf_waddr[0],1'b0,
                           {test_id,".ibuf_low_half_addr_select"});
                end else begin
                    e2e_ibuf_entry_high[ibuf_entry_index] = dut.ibuf_wdata;
                    check32({29'd0,dut.load_ibuf_dst_bank},{29'd0,e2e_ibuf_entry_bank[ibuf_entry_index]},
                            {test_id,".ibuf_low_high_same_bank"});

                    // Both halves must address the same logical row, while
                    // the physical half-select bit must change from 0 to 1.
                    check32({27'd0,dut.ibuf_waddr[5:1]},
                            {27'd0,e2e_ibuf_entry_addr[ibuf_entry_index][5:1]},
                            {test_id,".ibuf_low_high_same_row"});
                    check1(dut.ibuf_waddr[0],1'b1,
                           {test_id,".ibuf_high_half_addr_select"});
                    if (ibuf_entry_index + 1 > e2e_ibuf_entry_count)
                        e2e_ibuf_entry_count = ibuf_entry_index + 1;
                end
            end
            if (rgb_v != 0) begin
                // RGB expands to {lane3=0,B,G,R} in the low half and an
                // all-zero high half. This catches stale high-lane data even
                // though IC tail masking could otherwise hide it numerically.
                if ((e2e_last_ibuf_writes & 1) == 1)
                    check32({24'd0,dut.ibuf_wdata[31:24]},32'd0,
                            {test_id,".rgb_lane3_zero"});
                else
                    check32(dut.ibuf_wdata,32'd0,{test_id,".rgb_high_half_zero"});
            end
        end
        if (e2e_r_accepted && (e2e_r_cmd_accepted == 2'd2))
            e2e_last_input_r_beats = e2e_last_input_r_beats + 1;
        if ((observation_scope_v == 0) && e2e_w_accepted) begin
            check1(store_ctx_active,1'b1,{test_id,".DATA.W_during_store"});
            e2e_expected_store_row = e2e_store_w_ordinal/(e2e_store_tile_w*2);
            e2e_expected_store_col = (e2e_store_w_ordinal/2)%e2e_store_tile_w;
            e2e_expected_word = 0;
            e2e_expected_strb = 0;
            for (integer byteidx=0; byteidx<4; byteidx++) begin
                e2e_expected_oc = e2e_store_ocb*8 +
                    (e2e_store_w_ordinal%2)*4+byteidx;
                e2e_expected_byte = 0;
                if (e2e_expected_oc < cout_v) begin
                    e2e_expected_strb |= (1 << byteidx);
                    e2e_expected_sum = 0;
                    for (integer ics=0; ics<cin_v; ics++)
                        for (integer kys=0; kys<kh_v; kys++)
                            for (integer kxs=0; kxs<kw_v; kxs++) begin
                                e2e_expected_iy = (e2e_store_tile_y+e2e_expected_store_row)*stride_v-pad_v+kys;
                                e2e_expected_ix = (e2e_store_tile_x+e2e_expected_store_col)*stride_v-pad_v+kxs;
                                if (e2e_expected_iy>=0 && e2e_expected_iy<ih_v &&
                                    e2e_expected_ix>=0 && e2e_expected_ix<iw_v)
                                    e2e_expected_sum +=
                                        tb_input_pattern(e2e_expected_iy,e2e_expected_ix,ics,seed_v)*
                                        tb_weight_pattern(ics,kys,kxs,e2e_expected_oc,seed_v);
                            end
                    e2e_expected_bias = 0;
                    if (seed_v>=1700 && seed_v<1800)
                        e2e_expected_bias = (e2e_expected_oc&1) ?
                            32'sh8000_0000 : 32'sh7FFF_FFFF;
                    else if (seed_v>=1800 && seed_v<1900)
                        e2e_expected_bias = 191;
                    else if (seed_v>=1900 && seed_v<2000)
                        e2e_expected_bias = -192;
                    e2e_expected_byte = tb_requant_ref(e2e_expected_sum,
                        e2e_expected_bias,requant_mul_v,requant_shift_v);
                end
                e2e_expected_word |= ((e2e_expected_byte & 255) << (byteidx*8));
            end
            check32({28'd0,e2e_wstrb_accepted},e2e_expected_strb,
                    $sformatf("%s.DATA.STORE_STRB.beat%0d",test_id,e2e_store_w_ordinal));
            check32(e2e_wdata_accepted,e2e_expected_word,
                    $sformatf("%s.DATA.STORE_WDATA.tile%0d.row%0d.col%0d.half%0d",
                        test_id,store_ordinal-1,e2e_expected_store_row,
                        e2e_expected_store_col,e2e_store_w_ordinal%2));
            check1(e2e_wlast_accepted,
                   ((e2e_store_w_ordinal%(e2e_store_tile_w*2)) ==
                        e2e_store_tile_w*2-1),
                   {test_id,".DATA.STORE_WLAST"});
            e2e_store_w_ordinal++;
            e2e_last_full_e2e_store_beats_checked++;
        end
        // E2E uses the posedge-accepted transfer; directed scopes retain
        // their original traffic counter behavior.
        if ((observation_scope_v == 0) ? e2e_w_accepted :
            (mem_wvalid && mem_wready))
            e2e_last_w_beats = e2e_last_w_beats + 1;
        if (dut.wbuf_we) begin
            if (e2e_last_wbuf_writes == 0) begin
                e2e_first_wbuf_bank_we = dut.wbuf_bank_we;
                for (lane=0; lane<8; lane=lane+1)
                    e2e_first_wbuf_data[lane] = dut.wbuf_wdata[lane];
            end
            e2e_last_wbuf_write_set_mask[dut.wbuf_wbank] = 1'b1;
            check32({24'd0,dut.wbuf_bank_we},32'h0000_00FF,
                    {test_id,".wbuf_bank_enable_matches_oc_mask"});
            if (observation_scope_v == 0) begin
                if (residency_active_expected != 0) begin
                    e2e_wbuf_ocb = (e2e_last_weight_load_entries-1) / ic_blocks;
                    e2e_wbuf_cb = (e2e_last_weight_load_entries-1) % ic_blocks;
                end else begin
                    e2e_wbuf_ocb = (e2e_last_weight_load_entries-1) /
                                     (p_tiles*ic_blocks);
                    e2e_wbuf_cb = (e2e_last_weight_load_entries-1) % ic_blocks;
                end
                // Independent residency slot and physical Ping/Pong mapping.
                check32({31'd0,dut.wbuf_wbank},e2e_wbuf_cb%2,
                        {test_id,".DATA.WBUF_write_set"});
                check32({24'd0,dut.wbuf_waddr},
                        e2e_wbuf_row_ordinal +
                            ((residency_active_expected != 0) ?
                              (e2e_wbuf_cb/2)*8*kh_v*kw_v : 0),
                        {test_id,".DATA.WBUF_physical_row"});
                e2e_expected_ic_lane = e2e_wbuf_row_ordinal / (kh_v*kw_v);
                e2e_expected_ky = (e2e_wbuf_row_ordinal / kw_v) % kh_v;
                e2e_expected_kx = e2e_wbuf_row_ordinal % kw_v;
                for (integer ocw=0; ocw<8; ocw++) begin
                    e2e_expected_ic = e2e_wbuf_cb*8+e2e_expected_ic_lane;
                    e2e_expected_oc = e2e_wbuf_ocb*8+ocw;
                    e2e_expected_weight_byte = 0;
                    if (e2e_expected_ic < cin_v && e2e_expected_oc < cout_v)
                        e2e_expected_weight_byte = tb_weight_pattern(
                            e2e_expected_ic,e2e_expected_ky,e2e_expected_kx,
                            e2e_expected_oc,seed_v);
                    check32({24'd0,dut.wbuf_wdata[ocw]},
                            {24'd0,e2e_expected_weight_byte},
                            $sformatf("%s.DATA.WBUF.cb%0d.row%0d.oc%0d",
                                test_id,e2e_wbuf_cb,e2e_wbuf_row_ordinal,
                                e2e_expected_oc));
                end
                e2e_last_full_e2e_wbuf_bytes_checked += 8;
                e2e_wbuf_row_ordinal++;
            end
            e2e_last_wbuf_writes = e2e_last_wbuf_writes + 1;
        end
        if (dut.wbuf_rd_en)
            e2e_last_wbuf_read_set_mask[dut.wbuf_rd_pp] = 1'b1;
        if (dut.bbuf_we) begin
            e2e_last_bbuf_writes = e2e_last_bbuf_writes + 1;
            if (observation_scope_v == 0) begin
                check1(e2e_bbuf_ordinal < cout_v,1'b1,
                       {test_id,".DATA.BBUF_no_extra_lane"});
                check32({29'd0,dut.bbuf_waddr},e2e_bbuf_ordinal%8,
                        {test_id,".DATA.BBUF_lane"});
                e2e_expected_bias = 0;
                if (seed_v>=1700 && seed_v<1800)
                    e2e_expected_bias = (e2e_bbuf_ordinal&1) ?
                        32'sh8000_0000 : 32'sh7FFF_FFFF;
                else if (seed_v>=1800 && seed_v<1900)
                    e2e_expected_bias = 191;
                else if (seed_v>=1900 && seed_v<2000)
                    e2e_expected_bias = -192;
                check32(dut.bbuf_wdata,e2e_expected_bias,
                        $sformatf("%s.DATA.BBUF_OC%0d",test_id,e2e_bbuf_ordinal));
                e2e_bbuf_ordinal++;
            end
        end
        // V7: group-boundary metadata G1..G8 is captured before the
        // first word of Input Union row (group_idx * stride_v).
        // Recompute prior bank occupancy independently from coordinates;
        // do not trust DUT bank counts or DUT metadata for expected values.
        if (observation_scope_v == 0 && dut.ibuf_meta_we) begin
            e2e_ibuf_tile_ord = (e2e_last_input_load_entries-1)/ic_blocks;
            e2e_ibuf_tile_ord = e2e_ibuf_tile_ord%p_tiles;
            e2e_ibuf_tile_y = (e2e_ibuf_tile_ord/tiles_w)*pt_h;
            e2e_ibuf_tile_x = (e2e_ibuf_tile_ord%tiles_w)*pt_w;
            e2e_ibuf_local_h = oh_v-e2e_ibuf_tile_y;
            if (e2e_ibuf_local_h>pt_h) e2e_ibuf_local_h=pt_h;
            e2e_ibuf_local_w = ow_v-e2e_ibuf_tile_x;
            if (e2e_ibuf_local_w>pt_w) e2e_ibuf_local_w=pt_w;
            e2e_ibuf_union_h = (e2e_ibuf_local_h-1)*stride_v+kh_v;
            e2e_ibuf_union_w = (e2e_ibuf_local_w-1)*stride_v+kw_v;
            // e2e_meta_row_ordinal is the ordinal among emitted G1..G8
            // boundaries, NOT the original dense Input Union Row number.
            check1(e2e_meta_row_ordinal < 8 &&
                   ((e2e_meta_row_ordinal+1)*stride_v < e2e_ibuf_union_h),
                   1'b1,{test_id,".DATA.IBUF_meta_no_extra_group"});
            check32({29'd0,dut.ibuf_meta_wslot},e2e_meta_row_ordinal,
                    {test_id,".DATA.IBUF_meta_group_slot"});
            for (integer bm=0; bm<8; bm++) begin
                e2e_meta_expected_count = 0;
                for (e2e_meta_prev_row=0;
                     e2e_meta_prev_row<(e2e_meta_row_ordinal+1)*stride_v;
                     e2e_meta_prev_row++) begin
                    for (e2e_meta_prev_col=0;
                         e2e_meta_prev_col<e2e_ibuf_union_w;
                         e2e_meta_prev_col++) begin
                        e2e_meta_bank =
                            ((e2e_meta_prev_row/stride_v)*e2e_ibuf_local_w+
                             (e2e_meta_prev_col/stride_v))%8;
                        if (e2e_meta_bank==bm) e2e_meta_expected_count++;
                    end
                end
                check32({27'd0,dut.ibuf_meta_wbase[bm]},e2e_meta_expected_count,
                        $sformatf("%s.DATA.IBUF_meta_bank%0d_G%0d",
                                  test_id,bm,e2e_meta_row_ordinal+1));
            end
            e2e_meta_row_ordinal++;
            e2e_meta_rows_checked++;
        end
        if (dut.obuf_we) begin
            check1(pp_entry_ordinal < pp_active_p_count,1'b1,
                   {test_id,".no_extra_postprocess_P"});
            check32({30'd0,dut.post_p_batch_idx},(pp_entry_ordinal >> 3),
                    {test_id,".postprocess_batch_at_write"});
            check32({29'd0,dut.post_p_lane},(pp_entry_ordinal & 7),
                    {test_id,".postprocess_lane_at_write"});
            check32({27'd0,dut.obuf_waddr},pp_entry_ordinal,
                    {test_id,".postprocess_obuf_addr_at_write"});
            if (observation_scope_v == 0) begin
                // The Postprocess position comes from the independent store
                // tile ordinal; use TB convolution reference, not PE PSUM.
                e2e_expected_tile = (e2e_last_postprocess_entries-1) % p_tiles;
                e2e_expected_ocb = (e2e_last_postprocess_entries-1) / p_tiles;
                e2e_expected_tile_y = (e2e_expected_tile/tiles_w)*pt_h;
                e2e_expected_tile_x = (e2e_expected_tile%tiles_w)*pt_w;
                e2e_expected_local_w = ow_v-e2e_expected_tile_x;
                if (e2e_expected_local_w > pt_w) e2e_expected_local_w=pt_w;
                e2e_expected_iy = e2e_expected_tile_y + pp_entry_ordinal/e2e_expected_local_w;
                e2e_expected_ix = e2e_expected_tile_x + pp_entry_ordinal%e2e_expected_local_w;
                for (integer ocp=0; ocp<8; ocp++) begin
                    e2e_expected_oc = e2e_expected_ocb*8+ocp;
                    e2e_expected_sum = 0;
                    e2e_expected_bias = 0;
                    e2e_expected_byte = 0;
                    if (e2e_expected_oc < cout_v) begin
                        for (integer icp=0; icp<cin_v; icp++)
                            for (integer kyp=0; kyp<kh_v; kyp++)
                                for (integer kxp=0; kxp<kw_v; kxp++) begin
                                    e2e_expected_iy = (e2e_expected_tile_y +
                                        pp_entry_ordinal/e2e_expected_local_w)*stride_v-pad_v+kyp;
                                    e2e_expected_ix = (e2e_expected_tile_x +
                                        pp_entry_ordinal%e2e_expected_local_w)*stride_v-pad_v+kxp;
                                    if (e2e_expected_iy >= 0 && e2e_expected_iy < ih_v &&
                                        e2e_expected_ix >= 0 && e2e_expected_ix < iw_v)
                                        e2e_expected_sum +=
                                            tb_input_pattern(e2e_expected_iy,e2e_expected_ix,
                                                icp,seed_v)*
                                            tb_weight_pattern(icp,kyp,kxp,e2e_expected_oc,seed_v);
                                end
                        if ((seed_v>=1700) && (seed_v<1800))
                            e2e_expected_bias = (e2e_expected_oc & 1) ?
                                32'sh8000_0000 : 32'sh7FFF_FFFF;
                        else if ((seed_v>=1800) && (seed_v<1900))
                            e2e_expected_bias = 191;
                        else if ((seed_v>=1900) && (seed_v<2000))
                            e2e_expected_bias = -192;
                        check32(dut.post_psum[ocp],e2e_expected_sum,
                            $sformatf("%s.DATA.PSUM.oc%0d.tile%0d.p%0d",
                                test_id,e2e_expected_oc,e2e_expected_tile,pp_entry_ordinal));
                        e2e_last_full_e2e_psums_checked++;
                        // Cover an ACTUALLY PROCESSED PSUM + Bias combination,
                        // not merely the pattern-generator configuration.
                        if (seed_v>=1800 && seed_v<2000) begin
                            if ((e2e_expected_sum+e2e_expected_bias)>0 &&
                                (((e2e_expected_sum+e2e_expected_bias)&127)==64))
                                e2e_last_pos_half_round_hits++;
                            if ((e2e_expected_sum+e2e_expected_bias)<0 &&
                                (((-(e2e_expected_sum+e2e_expected_bias))&127)==64))
                                e2e_last_neg_half_round_hits++;
                            if ((e2e_expected_sum+e2e_expected_bias)>=16320)
                                e2e_last_pos_saturation_hits++;
                            if ((e2e_expected_sum+e2e_expected_bias)<=-16448)
                                e2e_last_neg_saturation_hits++;
                        end
                        e2e_expected_byte = tb_requant_ref(e2e_expected_sum,
                            e2e_expected_bias,requant_mul_v,requant_shift_v);
                    end
                    check32({24'd0,dut.obuf_wdata[ocp*8 +: 8]},
                            {24'd0,e2e_expected_byte[7:0]},
                            $sformatf("%s.DATA.OBUF.oc%0d.tile%0d.p%0d",
                                test_id,e2e_expected_oc,e2e_expected_tile,pp_entry_ordinal));
                    e2e_last_full_e2e_obuf_bytes_checked++;
                end
            end
            pp_entry_ordinal++;
            e2e_last_obuf_writes = e2e_last_obuf_writes + 1;
        end

        if (dut.input_load_done && !prev_input_load_done)begin
            e2e_last_input_load_dones = e2e_last_input_load_dones + 1;
        end
        if (dut.weight_load_done && !prev_weight_load_done)begin
            e2e_last_weight_load_dones = e2e_last_weight_load_dones + 1;
        end
        if (dut.bias_load_done && !prev_bias_load_done)begin
            e2e_last_bias_load_dones = e2e_last_bias_load_dones + 1;
        end

        if (dut.input_load_start && !prev_input_load_start) begin
            e2e_last_input_load_entries = e2e_last_input_load_entries + 1;
            if (observation_scope_v == 0) begin
                e2e_ibuf_half_ordinal = 0;
                e2e_meta_row_ordinal = 0;
                for (integer bs=0; bs<8; bs++) e2e_ibuf_bank_count[bs]=0;
            end
        end

        if (dut.weight_load_start && !prev_weight_load_start) begin
            e2e_last_weight_load_entries = e2e_last_weight_load_entries + 1;
            if (observation_scope_v == 0)
                e2e_wbuf_row_ordinal = 0;

            check1(e2e_last_input_load_entries >= e2e_last_weight_load_entries,1'b1,
                   {test_id,".weight_prefill_after_input_start"});
            check1(e2e_last_input_load_dones >= e2e_last_weight_load_entries,1'b1,
                   {test_id,".weight_prefill_after_input_done"});
        end
        if (dut.bias_load_start && !prev_bias_load_start)
            e2e_last_bias_load_entries = e2e_last_bias_load_entries + 1;

        // Compute completion is defined by the final C3 commit, not by
        // C0 issue, C1 buffer read, or C2 distributor completion. When C2
        // presents its final beat, the preceding one/two cycles correspond
        // to the last C1/C0 progress in this fixed four-stage pipeline.
        if (dut.c2_valid && dut.c2_last) begin
            // The history proxy is unambiguous on the first C_BLOCK; later
            // blocks may legitimately have a previous block's done pulse in
            // short history even though the current block is correct.
            if (e2e_last_compute_launches == 1) begin
                check1(compute_done_hist2,1'b0,{test_id,".C0_last_no_early_done"});
                check1(compute_done_hist1,1'b0,{test_id,".C1_last_no_early_done"});
            end
            check1(dut.compute_done,1'b0,{test_id,".C2_last_no_early_done"});
        end
        // C3 commit is itself registered by PE Array. The Sequencer samples
        // that registered final-commit indication on the next posedge and
        // raises compute_done after that edge. Therefore these are adjacent-
        // cycle checks, not same-cycle equivalence checks.
        if (prev_c3_final_commit)
            check1(dut.compute_done,1'b1,
                   {test_id,".final_C3_generates_done_next_cycle"});
        if (dut.compute_done)
            check1(prev_c3_final_commit,1'b1,
                   {test_id,".done_requires_previous_final_C3"});

        // Global protocol/control invariants on every active cycle.
        if (dut.compute_start) begin
            // A new autonomous CB launch starts a new independent request
            // stream; the launch context must be checked without force.
            check32(seq_req_ordinal,seq_expected_total_reqs,
                    {test_id,".previous_cb_full_request_stream"});
            if (observation_scope_v == 0) begin
                if (e2e_last_compute_launches != 0) begin
                    check32(e2e_c1_req_ordinal,seq_expected_total_reqs,
                            {test_id,".DATA.previous_CB_C1_token_count"});
                    check32(e2e_c2_req_ordinal,seq_expected_total_reqs,
                            {test_id,".DATA.previous_CB_C2_token_count"});
                    check32(e2e_c3_req_ordinal,seq_expected_total_reqs,
                            {test_id,".DATA.previous_CB_C3_token_count"});
                end
                e2e_c1_req_ordinal = 0;
                e2e_c2_req_ordinal = 0;
                e2e_c3_req_ordinal = 0;
            end
            seq_req_ordinal = 0;
            seq_active_p_count = dut.current_p_tile_h * dut.current_p_tile_w;
            seq_expected_total_reqs = ((seq_active_p_count+7)/8)*8*kh_v*kw_v;
            e2e_last_compute_set_mask[dut.compute_bank] = 1'b1;
            e2e_last_compute_launches = e2e_last_compute_launches + 1;
            check1(dut.u_compute_sequencer.compute_start_ready,1'b1,{test_id,".compute_start_has_ready"});
            check1(e2e_last_input_load_dones >= e2e_last_compute_launches,1'b1,
                   {test_id,".compute_after_input_prefill_done"});
            if (residency_active_expected == 0)
                check1(e2e_last_weight_load_dones >= e2e_last_compute_launches,1'b1,
                       {test_id,".compute_after_weight_prefill_done"});
            check32({31'd0,dut.u_npu_controller.compute_bank},
                    ((e2e_last_compute_launches-1) % ic_blocks) & 1,
                    $sformatf("%s.compute_bank_launch%0d",test_id,e2e_last_compute_launches-1));
        end

        // MAIN_RUN_LAUNCH is the RTL-defined clear point for the sticky
        // completion-history flags. Observe the state immediately after the
        // launch cycle has retired, when the clears are visible.
        if ((prev_main_state == 4'd6) &&
            (dut.u_npu_controller.main_state_q != 4'd6)) begin
            check1(dut.u_npu_controller.compute_done_seen_q,1'b0,
                   {test_id,".compute_done_seen_cleared_at_launch"});
            check1(dut.u_npu_controller.prefetch_done_seen_q,1'b0,
                   {test_id,".prefetch_done_seen_cleared_at_launch"});
        end

        // Real Sequencer request stream: KW -> KH -> IC -> P_BATCH.
        // The oracle is the accepted ordinal, never the DUT counters.
        if (dut.seq_req_valid && dut.seq_req_ready) begin
            check1(seq_req_ordinal < seq_expected_total_reqs,1'b1,
                   {test_id,".no_extra_sequencer_request"});
            if (seq_expected_total_reqs > 0 &&
                seq_req_ordinal < seq_expected_total_reqs) begin
                seq_expected_batch = seq_req_ordinal / (8*kh_v*kw_v);
                seq_expected_ic = (seq_req_ordinal / (kh_v*kw_v)) % 8;
                seq_expected_kh = (seq_req_ordinal / kw_v) % kh_v;
                seq_expected_kw = seq_req_ordinal % kw_v;
                seq_expected_mask = seq_active_p_count - seq_expected_batch*8;
                if (seq_expected_mask >= 8) seq_expected_mask = 8'hFF;
                else seq_expected_mask = (1 << seq_expected_mask) - 1;
                if (detailed_seq_check) begin
                    check32(dut.seq_req_p_batch_idx,seq_expected_batch,
                            {test_id,".sequencer_batch_order"});
                    check32({29'd0,dut.seq_req_ic_idx},seq_expected_ic,
                            {test_id,".sequencer_ic_order"});
                    check32({24'd0,dut.seq_req_kh_idx},seq_expected_kh,
                            {test_id,".sequencer_kh_order"});
                    check32({24'd0,dut.seq_req_kw_idx},seq_expected_kw,
                            {test_id,".sequencer_kw_order"});
                    check32({24'd0,dut.seq_req_p_valid_mask},seq_expected_mask,
                            {test_id,".sequencer_p_mask"});
                end
                seq_req_ordinal++;
                e2e_last_sequencer_accepted_reqs++;
            end
        end

        if ((dut.u_npu_controller.main_state_q == 4'd3) && (prev_main_state != 4'd3)) begin
            tile_ordinal = e2e_last_tile_entries;
            expected_ocb = tile_ordinal / p_tiles;
            expected_tile_index = tile_ordinal % p_tiles;
            expected_tile_oh = (expected_tile_index / tiles_w) * pt_h;
            expected_tile_ow = (expected_tile_index % tiles_w) * pt_w;
            expected_tile_h = oh_v - expected_tile_oh;
            if (expected_tile_h > pt_h) expected_tile_h = pt_h;
            expected_tile_w = ow_v - expected_tile_ow;
            if (expected_tile_w > pt_w) expected_tile_w = pt_w;
            remaining_oc = cout_v - expected_ocb*8;
            if (remaining_oc >= 8) expected_oc_mask = 8'hFF;
            else expected_oc_mask = (1 << remaining_oc) - 1;

            check32(dut.u_npu_controller.current_oc_base, expected_ocb*8,
                    $sformatf("%s.tile%0d.oc_base",test_id,tile_ordinal));
            check32(dut.current_p_tile_oh, expected_tile_oh,
                    $sformatf("%s.tile%0d.oh",test_id,tile_ordinal));
            check32(dut.current_p_tile_ow, expected_tile_ow,
                    $sformatf("%s.tile%0d.ow",test_id,tile_ordinal));
            check32(dut.current_p_tile_h, expected_tile_h,
                    $sformatf("%s.tile%0d.h",test_id,tile_ordinal));
            check32(dut.current_p_tile_w, expected_tile_w,
                    $sformatf("%s.tile%0d.w",test_id,tile_ordinal));
            check32({24'd0,dut.oc_valid_mask}, expected_oc_mask,
                    $sformatf("%s.tile%0d.oc_mask",test_id,tile_ordinal));
            e2e_last_tile_entries = e2e_last_tile_entries + 1;
        end

        if ((dut.u_npu_controller.main_state_q == 4'd11) && (prev_main_state != 4'd11)) begin
            // Each postprocess has independent P indexing for its tile.
            check32(pp_entry_ordinal,pp_active_p_count,
                    {test_id,".previous_postprocess_P_covered"});
            pp_entry_ordinal = 0;
            pp_active_p_count = dut.current_p_tile_h * dut.current_p_tile_w;
            e2e_last_pp_bank_mask[dut.postprocess_obuf_bank] = 1'b1;
            e2e_last_postprocess_entries = e2e_last_postprocess_entries + 1;
            if (e2e_last_postprocess_entries == 1)
                e2e_last_post_psum00 = dut.u_pe_array.pe_psum[0][0];
            if (prev_pp_bank_valid && (dut.postprocess_obuf_bank != prev_pp_bank))
                e2e_last_obuf_bank_switches = e2e_last_obuf_bank_switches + 1;
            prev_pp_bank = dut.postprocess_obuf_bank;
            prev_pp_bank_valid = 1'b1;
        end

        if (dut.output_store_start) begin
            e2e_last_store_bank_mask[dut.output_store_bank] = 1'b1;
            e2e_last_store_starts = e2e_last_store_starts + 1;
            expected_ocb = store_ordinal / p_tiles;
            expected_tile_index = store_ordinal % p_tiles;
            expected_tile_oh = (expected_tile_index / tiles_w) * pt_h;
            expected_tile_ow = (expected_tile_index % tiles_w) * pt_w;
            expected_tile_h = oh_v - expected_tile_oh;
            if (expected_tile_h > pt_h) expected_tile_h = pt_h;
            expected_tile_w = ow_v - expected_tile_ow;
            if (expected_tile_w > pt_w) expected_tile_w = pt_w;
            remaining_oc = cout_v - expected_ocb*8;
            if (remaining_oc >= 8) expected_oc_mask = 8'hFF;
            else expected_oc_mask = (1 << remaining_oc) - 1;

            check32(dut.output_store_oc_base,expected_ocb*8,
                    $sformatf("%s.store%0d.oc_base_snapshot",test_id,store_ordinal));
            check32(dut.output_store_p_tile_oh,expected_tile_oh,
                    $sformatf("%s.store%0d.oh_snapshot",test_id,store_ordinal));
            check32(dut.output_store_p_tile_ow,expected_tile_ow,
                    $sformatf("%s.store%0d.ow_snapshot",test_id,store_ordinal));
            check32(dut.output_store_p_tile_h,expected_tile_h,
                    $sformatf("%s.store%0d.h_snapshot",test_id,store_ordinal));
            check32(dut.output_store_p_tile_w,expected_tile_w,
                    $sformatf("%s.store%0d.w_snapshot",test_id,store_ordinal));
            check32({24'd0,dut.output_store_oc_valid_mask},expected_oc_mask,
                    $sformatf("%s.store%0d.mask_snapshot",test_id,store_ordinal));
            store_ordinal = store_ordinal + 1;

            store_ctx_active = 1'b1;
            store_bank_hold = dut.output_store_bank;
            store_oc_base_hold = dut.output_store_oc_base;
            store_oh_hold = dut.output_store_p_tile_oh;
            store_ow_hold = dut.output_store_p_tile_ow;
            store_h_hold = dut.output_store_p_tile_h;
            store_w_hold = dut.output_store_p_tile_w;
            store_mask_hold = dut.output_store_oc_valid_mask;
            store_expected_aw_rows = expected_tile_h;
            store_aw_rows_seen = 0;
            if (observation_scope_v == 0) begin
                e2e_store_w_ordinal = 0;
            end
            e2e_store_ocb = expected_ocb;
            e2e_store_tile_y = expected_tile_oh;
            e2e_store_tile_x = expected_tile_ow;
            e2e_store_tile_w = expected_tile_w;
            // Store snapshot fields are checked against the independent
            // tile ordinal above. Count changes in the *observed* snapshot.
            if (!e2e_store_seen_previous ||
                e2e_store_last_ocb != (dut.output_store_oc_base / 8) ||
                e2e_store_last_tile_y != dut.output_store_p_tile_oh ||
                e2e_store_last_tile_x != dut.output_store_p_tile_ow)
                e2e_last_distinct_store_contexts++;
            e2e_store_seen_previous = 1;
            e2e_store_last_ocb = dut.output_store_oc_base / 8;
            e2e_store_last_tile_y = dut.output_store_p_tile_oh;
            e2e_store_last_tile_x = dut.output_store_p_tile_ow;

        end

        // Check the real Store command stream against the independently
        // derived tile/OC context. This is intentionally after START capture
        // so even an implementation that launches AW immediately is covered.
        if (e2e_aw_accepted) begin
            e2e_last_aw_bursts = e2e_last_aw_bursts + 1;
            check1(store_ctx_active,1'b1,{test_id,".AW_only_during_store_context"});
            expected_aw_addr = e2e_output_base_v +
                (((((store_oc_base_hold >> 3) * oh_v +
                    (store_oh_hold + store_aw_rows_seen)) * ow_v +
                    store_ow_hold) * 8));
            expected_aw_len = store_w_hold * 2;
            check32(e2e_awaddr_accepted,expected_aw_addr,
                    $sformatf("%s.store_row%0d.AWADDR",test_id,store_aw_rows_seen));
            check32({16'd0,e2e_awlen_accepted},expected_aw_len,
                    $sformatf("%s.store_row%0d.AWLEN",test_id,store_aw_rows_seen));
            store_aw_rows_seen = store_aw_rows_seen + 1;
            check1(store_aw_rows_seen <= store_expected_aw_rows,1'b1,
                   {test_id,".no_extra_store_row_burst"});
        end

        if (store_ctx_active) begin
            if (dut.output_store_done) begin
                check32(store_aw_rows_seen,store_expected_aw_rows,
                        {test_id,".exact_rows_per_store_context"});
                store_ctx_active = 1'b0;
                if (large_e2e_case_v) begin
                    large_e2e_completed_store_tiles++;

                    if ((large_e2e_completed_store_tiles % 1) == 0 ||
                        large_e2e_completed_store_tiles == expected_tiles) begin

                        $display(
                            "[E2E_PROGRESS][%s] store_tiles=%0d/%0d (%0d%%) compute_launches=%0d w_beats=%0d at %0t",
                            test_id,
                            large_e2e_completed_store_tiles,
                            expected_tiles,
                            (100 * large_e2e_completed_store_tiles) / expected_tiles,
                            e2e_last_compute_launches,
                            e2e_last_w_beats,
                            $time
                        );
                    end
                end

            end else begin
                check1(dut.output_store_bank,store_bank_hold,{test_id,".store_bank_context_stable"});
                check32(dut.output_store_oc_base,store_oc_base_hold,{test_id,".store_oc_context_stable"});
                check32(dut.output_store_p_tile_oh,store_oh_hold,{test_id,".store_oh_context_stable"});
                check32(dut.output_store_p_tile_ow,store_ow_hold,{test_id,".store_ow_context_stable"});
                check32(dut.output_store_p_tile_h,store_h_hold,{test_id,".store_h_context_stable"});
                check32(dut.output_store_p_tile_w,store_w_hold,{test_id,".store_w_context_stable"});
                check32({24'd0,dut.output_store_oc_valid_mask},{24'd0,store_mask_hold},
                        {test_id,".store_mask_context_stable"});
            end
        end

        if (dut.obuf_we && (dut.u_npu_controller.out_state_q == 2'd2))
            check1(dut.obuf_wbank != dut.u_npu_controller.store_bank_q,1'b1,
                   {test_id,".producer_consumer_bank_isolation"});

        if (dut.u_npu_controller.obuf_busy_q == 2'b11) begin
            e2e_last_full_obuf_wait_count = e2e_last_full_obuf_wait_count + 1;
            check1(dut.postprocess_start,1'b0,{test_id,".no_postprocess_without_free_obuf"});
        end

        if ((dut.u_npu_mem_engine.rd_state_q != 0) && (dut.u_npu_mem_engine.wr_state_q != 0))
            e2e_last_rw_overlap_count = e2e_last_rw_overlap_count + 1;
        if ((dut.u_compute_sequencer.state_q != 0) && (dut.u_npu_mem_engine.wr_state_q != 0))
            e2e_last_compute_store_overlap_count = e2e_last_compute_store_overlap_count + 1;
        if ((dut.u_requant_unit.state_q != 0) && (dut.u_npu_mem_engine.wr_state_q != 0))
            e2e_last_pp_store_overlap_count = e2e_last_pp_store_overlap_count + 1;
        if ((dut.u_npu_mem_engine.rd_state_q != 0) &&
            (dut.u_compute_sequencer.state_q != 0) &&
            (dut.u_npu_mem_engine.wr_state_q != 0))
            e2e_last_load_compute_store_overlap_count =
                e2e_last_load_compute_store_overlap_count + 1;

        // Busy overlap is a scheduling metric, NOT evidence of data activity.
        // These stronger counters require actual valid operations.
        if ((test_id == "V5.24") || (test_id == "V5.25") ||
            (test_id == "V5.26") || (observation_scope_v == 0)) begin
            if (dut.obuf_we && mem_wvalid)
                e2e_last_pp_store_active_cycles++;
            if (dut.c3_commit_valid && mem_wvalid)
                e2e_last_compute_store_active_cycles++;
            if ((dut.ibuf_we || dut.wbuf_we) && dut.c3_commit_valid && mem_wvalid)
                e2e_last_load_compute_store_active_cycles++;
        end
        // A producer wait means the selected producer bank is busy.
        // The other OBUF bank may already be free.
        if (((test_id == "V5.27") || (test_id == "V5.28")) &&
            dut.u_npu_controller.main_state_q ==
                dut.u_npu_controller.MAIN_WAIT_OBUF &&
            dut.u_npu_controller.obuf_busy_q[dut.u_npu_controller.producer_bank_q])
            e2e_last_producer_wait_cycles++;

        compute_done_hist2 = compute_done_hist1;
        compute_done_hist1 = dut.compute_done;
        prev_c3_final_commit = dut.c3_commit_valid && dut.c3_last_commit;
        prev_main_state = dut.u_npu_controller.main_state_q;
        if(dut.u_npu_controller.main_state_q != prev_main_state)begin
            $display("[E2E_INIT][%s] main_state_q = %d", test_id,dut.u_npu_controller.main_state_q);
        end
        prev_out_state = dut.u_npu_controller.out_state_q;
        prev_input_load_start = dut.input_load_start;
        prev_weight_load_start = dut.weight_load_start;
        prev_bias_load_start = dut.bias_load_start;
        prev_input_load_done = dut.input_load_done;
        prev_weight_load_done = dut.weight_load_done;
        prev_bias_load_done = dut.bias_load_done;

        // Directed stage probes terminate as soon as the target DUT boundary
        // is exercised. They do NOT require downstream Requant / Store / Final
        // convolution Golden to succeed.
        if ((observation_scope_v == 1) &&
            (e2e_last_input_load_dones > 0) &&
            (e2e_last_weight_load_dones > 0)) begin
            observation_cutpoint_hit = 1'b1;
            break;
        end
        if ((observation_scope_v == 2) &&
            (e2e_last_postprocess_entries > 0)) begin
            observation_cutpoint_hit = 1'b1;
            break;
        end
    end

    if (observation_cutpoint_hit) begin
        // No END-OF-JOB or numerical comparison is appropriate before the
        // downstream stages have even been allowed to run.
        if (observation_scope_v == 1) begin
            check1(e2e_last_ibuf_writes > 0,1'b1,
                   {test_id,".load_probe_observed_ibuf_write"});
            check1(e2e_last_wbuf_writes > 0,1'b1,
                   {test_id,".load_probe_observed_wbuf_write"});
            // Leave Input Buffer metadata intact for V3.7/V3.8 and V3.12-16
            // post-probe checks. The caller explicitly resets before any
            // subsequent force-based directed AddrGen stimulus.
        end else if (observation_scope_v == 2) begin
            check1(e2e_last_compute_launches > 0,1'b1,
                   {test_id,".compute_probe_observed_launch"});
            check1(e2e_last_c3_valid_cycles > 0,1'b1,
                   {test_id,".compute_probe_observed_C3_commit"});
            check32(seq_req_ordinal,seq_expected_total_reqs,
                    {test_id,".compute_probe_all_requests_accepted"});
            // Preserve PSUM for the caller's own directed checks. The next
            // testcase always performs an independent clean reset.
        end
        if (finish_after_run_v != 0)
            finish_test(test_id);
        return;
    end

    if (dut.npu_done !== 1'b1)
        $fatal(1,"[%s] NPU timeout main_state=%0d rd_state=%0d wr_state=%0d",
               test_id,dut.u_npu_controller.main_state_q,
               dut.u_npu_mem_engine.rd_state_q,dut.u_npu_mem_engine.wr_state_q);

    if (test_id == "V3.38" && observation_scope_v == 3) begin
        check1(v338_released_on_next_pp,1'b1,
               {test_id,".next_PP_released_WREADY"});
        check1(v338_w_stall_cycles > 0,1'b1,
               {test_id,".previous_Store_W_stalled"});
        check1(e2e_last_pp_store_overlap_count > 0,1'b1,
               {test_id,".PP_Store_overlap_observed"});
    end

    if (test_id == "V5.24" || test_id == "V5.25" || test_id == "V5.26")
        $display("[ACTIVITY][%s] PP_Store=%0d C3_Store=%0d Load_C3_Store=%0d",
                 test_id,e2e_last_pp_store_active_cycles,
                 e2e_last_compute_store_active_cycles,
                 e2e_last_load_compute_store_active_cycles);
    if (test_id == "V5.27" || test_id == "V5.28")
        $display("[ACTIVITY][%s] MAIN_WAIT_OBUF_cycles=%0d",test_id,
                 e2e_last_producer_wait_cycles);

    if (observation_scope_v == 0) begin
    check32(e2e_c1_req_ordinal,seq_expected_total_reqs,
            {test_id,".DATA.final_CB_C1_token_count"});
    check32(e2e_c2_req_ordinal,seq_expected_total_reqs,
            {test_id,".DATA.final_CB_C2_token_count"});
    check32(e2e_c3_req_ordinal,seq_expected_total_reqs,
            {test_id,".DATA.final_CB_C3_token_count"});
    check32(e2e_last_full_e2e_c2_tokens_checked,
            e2e_last_sequencer_accepted_reqs,
            {test_id,".DATA.all_E2E_C2_tokens_checked"});
    check32(e2e_bbuf_ordinal,cout_v,{test_id,".DATA.exact_BBUF_lanes"});
    check32(e2e_meta_rows_checked,e2e_meta_expected_rows,
            {test_id,".DATA.exact_IBUF_meta_group_boundaries"});
    check32(e2e_last_full_e2e_ibuf_halves_checked,expected_ibuf_writes,
            {test_id,".DATA.exact_IBUF_half_checks"});
    check32(e2e_last_full_e2e_wbuf_bytes_checked,
            e2e_last_weight_load_entries*8*kh_v*kw_v*8,
            {test_id,".DATA.exact_WBUF_bytes_checked"});
    check32(e2e_last_full_e2e_psums_checked,oh_v*ow_v*cout_v,
            {test_id,".DATA.exact_valid_PSUM_checks"});
    check32(e2e_last_full_e2e_obuf_bytes_checked,oh_v*ow_v*oc_blocks*8,
            {test_id,".DATA.exact_OBUF_byte_checks"});
    check32(e2e_last_full_e2e_store_beats_checked,2*oh_v*ow_v*oc_blocks,
            {test_id,".DATA.exact_Store_beat_checks"});
    check32(seq_req_ordinal,seq_expected_total_reqs,
            {test_id,".last_cb_full_request_stream"});
    check32(pp_entry_ordinal,pp_active_p_count,
            {test_id,".last_postprocess_P_covered"});
    if (random_stall_v == 3) begin
        check1(deterministic_stall_done,1'b1,
               {test_id,".R_gap_injected"});
        check1(e2e_last_rvalid_gap_cycles >= 29,1'b1,
               {test_id,".R_gap_minimum_cycles"});
    end
    check1(dut.npu_busy,1'b0,{test_id,".busy_low_after_done"});
    check1(dut.npu_done,1'b1,{test_id,".done_asserted"});
    check32(e2e_last_tile_entries,expected_tiles,{test_id,".exact_tile_count"});
    check32(e2e_last_postprocess_entries,expected_tiles,{test_id,".exact_postprocess_count"});
    check32(e2e_last_store_starts,expected_tiles,{test_id,".exact_store_count"});
    check32(e2e_last_compute_launches,expected_tiles*ic_blocks,{test_id,".exact_compute_launch_count"});
    check32(e2e_last_input_load_entries,expected_tiles*ic_blocks,{test_id,".exact_input_load_count"});
    check32(e2e_last_input_load_dones,e2e_last_input_load_entries,{test_id,".every_input_load_completed"});
    check32(e2e_last_weight_load_dones,e2e_last_weight_load_entries,{test_id,".every_weight_load_completed"});
    check32(e2e_last_bias_load_entries,oc_blocks,{test_id,".exact_bias_load_count"});
    check32(e2e_last_bias_load_dones,e2e_last_bias_load_entries,{test_id,".every_bias_load_completed"});
    check32(e2e_last_ibuf_writes,expected_ibuf_writes,{test_id,".exact_ibuf_write_count"});
    if (rgb_v == 0)
        check32(e2e_last_input_r_beats,expected_input_r_beats,
                {test_id,".exact_native_input_read_beats"});
    check32(e2e_last_bbuf_writes,cout_v,{test_id,".exact_bias_lane_write_count"});
    check32(e2e_last_obuf_writes,oh_v*ow_v*oc_blocks,{test_id,".exact_obuf_write_count"});
    check32(e2e_last_aw_bursts,oc_blocks*tiles_w*oh_v,{test_id,".exact_store_row_burst_count"});
    check32(e2e_last_w_beats,2*oh_v*ow_v*oc_blocks,{test_id,".exact_store_write_beat_count"});
    if (residency_active_expected != 0)
        check32(e2e_last_weight_load_entries,oc_blocks*ic_blocks,
                {test_id,".residency_weight_load_count"});
    else
        check32(e2e_last_weight_load_entries,expected_tiles*ic_blocks,
                {test_id,".streaming_weight_load_count"});
    expected_wbuf_writes = e2e_last_weight_load_entries * 8 * kh_v * kw_v;
    check32(e2e_last_wbuf_writes,expected_wbuf_writes,{test_id,".exact_wbuf_write_count"});

    end // end strict end-to-end structural checks

    // The complete convolution reference check is exclusively for V7/V8.
    // V3-V6 stage-oriented integration tests must NOT fail because of an
    // unrelated upstream/downstream numerical convolution defect.
    if (observation_scope_v == 0) begin
    // Independent software-style Golden: sum every valid input/weight pair
    // over the kernel and all input channels, then INT8 saturate.
    for (ocb=0; ocb<oc_blocks; ocb=ocb+1)
        for (out_y=0; out_y<oh_v; out_y=out_y+1)
            for (out_x=0; out_x<ow_v; out_x=out_x+1)
                for (ocl=0; ocl<8; ocl=ocl+1) begin
                    sum_v = 0;
                    if (ocb*8+ocl < cout_v) begin
                        for (ic=0; ic<cin_v; ic=ic+1)
                            for (ky=0; ky<kh_v; ky=ky+1)
                                for (kx=0; kx<kw_v; kx=kx+1) begin
                                    y = out_y*stride_v - pad_v + ky;
                                    x = out_x*stride_v - pad_v + kx;
                                    if ((y>=0)&&(y<ih_v)&&(x>=0)&&(x<iw_v)) begin
                                        iv = tb_input_pattern(y,x,ic,seed_v);
                                        wv = tb_weight_pattern(ic,ky,kx,ocb*8+ocl,seed_v);
                                        sum_v = sum_v + iv*wv;
                                    end
                                end
                        bias_value_v = 32'sd0;
                        if ((seed_v >= 1700) && (seed_v < 1800))
                            bias_value_v = ((ocb*8+ocl) & 1) ? 32'sh8000_0000 : 32'sh7FFF_FFFF;
                        else if ((seed_v >= 1800) && (seed_v < 1900))
                            bias_value_v = 32'sd191;
                        else if ((seed_v >= 1900) && (seed_v < 2000))
                            bias_value_v = -32'sd192;
                        expected_v = tb_requant_ref(sum_v, bias_value_v,
                                                    requant_mul_v, requant_shift_v);
                    end else begin
                        expected_v = 0;
                    end

                    output_byte_addr = e2e_output_base_v +
                        (((ocb*oh_v*ow_v + out_y*ow_v + out_x)*8) + ocl);
                    bidx = output_byte_addr >> 2;
                    lane = output_byte_addr & 3;
                    got_byte = (u_dsram_model.mem[bidx] >> (lane*8)) & 8'hFF;
                    check32(got_byte, expected_v & 8'hFF,
                            $sformatf("%s.GOLDEN.oc%0d.y%0d.x%0d",
                                      test_id,ocb*8+ocl,out_y,out_x));
                end

    end // exclusive full convolution Golden

    dsram_random_r_gaps = 1'b0;
    dsram_random_w_stalls = 1'b0;
    dsram_arready_enable = 1'b1;
    dsram_awready_enable = 1'b1;
    dsram_wready_enable = 1'b1;
    dsram_rvalid_enable = 1'b1;

    // Let MAIN_DONE retire to IDLE before a no-reset follow-up run.
    for (integer idle_wait=0; idle_wait<20; idle_wait=idle_wait+1) begin
        if (dut.u_npu_controller.main_state_q == 4'd0)
            break;
        @(negedge clk);
    end
    check_job_recycled_idle({test_id,".post_run_recycled"});

    if (finish_after_run_v != 0)
        finish_test(test_id);
end
endtask

// Preserve the original full-golden entrypoint for V7 / V8 ONLY.
task run_e2e_conv_core(
    input integer cin_v, input integer cout_v,
    input integer oh_v, input integer ow_v,
    input integer kh_v, input integer kw_v,
    input integer stride_v, input integer pad_v,
    input integer pt_h, input integer pt_w,
    input integer rgb_v, input integer residency_v,
    input integer seed_v, input integer timing_seed_v, input integer random_stall_v,
    input string test_id,
    input integer reset_before_run_v,
    input integer finish_after_run_v
);
begin
    run_npu_observation_core(cin_v,cout_v,oh_v,ow_v,kh_v,kw_v,
        stride_v,pad_v,pt_h,pt_w,rgb_v,residency_v,
        seed_v,timing_seed_v,random_stall_v,test_id,
        reset_before_run_v,finish_after_run_v,0);
end
endtask

// Scope=1: exercise real Controller+Read Worker+AddrGen+Input/Weight
// buffering only, then stop before Compute/Postprocess/Store.
// Scope=2: exercise real C0-C3 compute up to the first Postprocess entry,
// leaving PSUM intact for a directed caller to inspect.
// Scope=3: observe the real multi-stage Controller scheduling lifecycle;
// no full numerical convolution Golden.
// Scope=4: observe true Postprocess/Store/DSRAM traffic and address checks;
// no full numerical convolution Golden.
task run_npu_load_probe(
    input integer cin_v, input integer cout_v,
    input integer oh_v, input integer ow_v,
    input integer kh_v, input integer kw_v,
    input integer stride_v, input integer pad_v,
    input integer pt_h, input integer pt_w,
    input integer rgb_v, input integer residency_v,
    input integer seed_v, input integer timing_seed_v, input integer random_stall_v,
    input string test_id,
    input integer reset_before_run_v,
    input integer finish_after_run_v
);
begin
    run_npu_observation_core(cin_v,cout_v,oh_v,ow_v,kh_v,kw_v,
        stride_v,pad_v,pt_h,pt_w,rgb_v,residency_v,
        seed_v,timing_seed_v,random_stall_v,test_id,
        reset_before_run_v,finish_after_run_v,1);
end
endtask

task run_npu_compute_probe(
    input integer cin_v, input integer cout_v,
    input integer oh_v, input integer ow_v,
    input integer kh_v, input integer kw_v,
    input integer stride_v, input integer pad_v,
    input integer pt_h, input integer pt_w,
    input integer rgb_v, input integer residency_v,
    input integer seed_v, input integer timing_seed_v, input integer random_stall_v,
    input string test_id,
    input integer reset_before_run_v,
    input integer finish_after_run_v
);
begin
    run_npu_observation_core(cin_v,cout_v,oh_v,ow_v,kh_v,kw_v,
        stride_v,pad_v,pt_h,pt_w,rgb_v,residency_v,
        seed_v,timing_seed_v,random_stall_v,test_id,
        reset_before_run_v,finish_after_run_v,2);
end
endtask

task run_npu_schedule_probe(
    input integer cin_v, input integer cout_v,
    input integer oh_v, input integer ow_v,
    input integer kh_v, input integer kw_v,
    input integer stride_v, input integer pad_v,
    input integer pt_h, input integer pt_w,
    input integer rgb_v, input integer residency_v,
    input integer seed_v, input integer timing_seed_v, input integer random_stall_v,
    input string test_id,
    input integer reset_before_run_v,
    input integer finish_after_run_v
);
begin
    run_npu_observation_core(cin_v,cout_v,oh_v,ow_v,kh_v,kw_v,
        stride_v,pad_v,pt_h,pt_w,rgb_v,residency_v,
        seed_v,timing_seed_v,random_stall_v,test_id,
        reset_before_run_v,finish_after_run_v,3);
end
endtask

task run_npu_store_probe(
    input integer cin_v, input integer cout_v,
    input integer oh_v, input integer ow_v,
    input integer kh_v, input integer kw_v,
    input integer stride_v, input integer pad_v,
    input integer pt_h, input integer pt_w,
    input integer rgb_v, input integer residency_v,
    input integer seed_v, input integer timing_seed_v, input integer random_stall_v,
    input string test_id,
    input integer reset_before_run_v,
    input integer finish_after_run_v
);
begin
    run_npu_observation_core(cin_v,cout_v,oh_v,ow_v,kh_v,kw_v,
        stride_v,pad_v,pt_h,pt_w,rgb_v,residency_v,
        seed_v,timing_seed_v,random_stall_v,test_id,
        reset_before_run_v,finish_after_run_v,4);
end
endtask

// Compatibility entry point used by the existing V7/V8 wrappers.
task run_e2e_conv(
    input integer cin_v, input integer cout_v,
    input integer oh_v, input integer ow_v,
    input integer kh_v, input integer kw_v,
    input integer stride_v, input integer pad_v,
    input integer pt_h, input integer pt_w,
    input integer rgb_v, input integer residency_v,
    input integer seed_v, input integer random_stall_v,
    input string test_id
);
begin
    run_e2e_conv_core(cin_v,cout_v,oh_v,ow_v,kh_v,kw_v,stride_v,pad_v,
                      pt_h,pt_w,rgb_v,residency_v,seed_v,seed_v,random_stall_v,
                      test_id,1,1);
end
endtask

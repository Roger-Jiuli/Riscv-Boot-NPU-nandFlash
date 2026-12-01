// V8 Random / stress testcases
// Keep the original registry/wrapper structure.  The runner below only makes
// each existing case drive the stress condition stated by testcase_registry.
    task run_v8_case(input integer idx, input string test_id);
        integer reps;
        integer n;
        integer seed;
        integer cin_v, cout_v, oh_v, ow_v;
        integer kh_v, kw_v, stride_v, pad_v;
        integer pt_h, pt_w, rgb_v, residency_v, stall_mode;
        integer reset_before_run_v;
        integer stall_observed_v;
        integer attempt_v;
        integer requested_pct;
        integer observed_pct;
        integer pct_tolerance;
        begin
            $display("[TEST][%s] Random / Stress / Coverage",test_id);

            // Large, single-layer full E2E jobs. Parameters are taken from
            // VGG16 Conv1_1 and Conv3_1; do not scale dimensions for runtime.
            if (idx == 27 || idx == 28) begin
                if (idx == 27) begin
                    // VGG16 Conv1_1: RGB 224x224x3 -> 224x224x64, K3/S1/P1.
                    run_e2e_conv_core(3,64,224,224,3,3,1,1,4,8,
                                      1,0,82727,82727,0,test_id,1,0);
                end else begin
                    // VGG16 Conv3_1: 56x56x128 -> 56x56x256, K3/S1/P1.
                    run_e2e_conv_core(128,256,56,56,3,3,1,1,4,8,
                                      0,0,82728,82728,0,test_id,1,0);
                end
                check1(dut.npu_done,1'b1,{test_id,".full_layer_completed"});
                finish_test(test_id);
                disable run_v8_case;
            end

            // Long random regressions: every iteration is checked by the full
            // E2E software Golden and by the common structural invariants.
            if (idx >= 11 && idx <= 20) begin
                reps = 1;
                if (idx == 11) reps = 100;
                if (idx == 12) reps = 500;
                if (idx == 13) reps = 1000;
                if (idx == 14 || idx == 15 || idx == 16 || idx == 20) reps = 32;
                if (idx == 17 || idx == 18 || idx == 19) reps = 24;

                for (n=0; n<reps; n=n+1) begin
                    seed = idx*101 + n*17 + 1;
                    cin_v = 1 + (seed % 29);
                    cout_v = 1 + ((seed*3) % 23);
                    oh_v = 1 + ((seed*5) % 6);
                    ow_v = 1 + ((seed*7) % 9);
                    kh_v = ((seed >> 2) & 1) ? 3 : 1;
                    kw_v = kh_v;
                    stride_v = ((seed >> 3) & 1) ? 2 : 1;
                    pad_v = (kh_v == 3) ? ((seed >> 4) & 1) : 0;
                    pt_h = 1 + ((seed*11) % ((oh_v < 4) ? oh_v : 4));
                    pt_w = 1 + ((seed*13) % ((ow_v < 8) ? ow_v : 8));
                    rgb_v = 0;
                    residency_v = seed & 1;
                    stall_mode = 0;

                    case (idx)
                        14: begin
                            // Bias toward IC/OC/P tails instead of multiples of 8.
                            cin_v = 1 + ((n*6 + 2) % 31);
                            if ((cin_v & 7) == 0) cin_v = cin_v + 1;
                            cout_v = 1 + ((n*10 + 4) % 31);
                            if ((cout_v & 7) == 0) cout_v = cout_v + 1;
                            ow_v = 1 + ((n*5 + 4) % 31);
                            if ((ow_v & 7) == 0) ow_v = ow_v + 1;
                            oh_v = 1; pt_h = 1;
                            pt_w = (ow_v < 8) ? ow_v : 8;
                        end
                        15: begin
                            // P batch boundaries: 7/8/9/15/16/17/31/32.
                            case (n & 7)
                                0: ow_v=7;  1: ow_v=8;  2: ow_v=9;  3: ow_v=15;
                                4: ow_v=16; 5: ow_v=17; 6: ow_v=31; default: ow_v=32;
                            endcase
                            oh_v=1; pt_h=1; pt_w=ow_v;
                        end
                        16: begin
                            // K1 boundary-biased values on both sides of the
                            // 64-C_BLOCK / 512-channel residency limit.
                            case (n & 7)
                                0: cin_v=489; 1: cin_v=496; 2: cin_v=504; 3: cin_v=511;
                                4: cin_v=512; 5: cin_v=513; 6: cin_v=520; default: cin_v=527;
                            endcase
                            cout_v=8; oh_v=1; ow_v=1; kh_v=1; kw_v=1;
                            pt_h=1; pt_w=1; residency_v=1;
                        end
                        17: begin
                            // Existing common pattern maps seed>=1700 to alternating
                            // signed INT8 extrema, stressing MAC sign/width.
                            seed = 1700 + n;
                            cin_v=8 + (n%9); cout_v=8; oh_v=2; ow_v=2;
                        end
                        18: begin
                            // Alternate exact +127.5 and -128.5 requant cases.
                            // The common E2E runner supplies the matching Bias
                            // and shift, so rounding and both saturation rails
                            // are checked through the real datapath.
                            seed = (n & 1) ? (1900 + n) : (1800 + n);
                            cin_v=1; cout_v=8; oh_v=2; ow_v=2;
                            kh_v=1; kw_v=1; stride_v=1; pad_v=0;
                            pt_h=1; pt_w=2;
                        end
                        19: begin
                            kh_v = ((n % 3) == 0) ? 1 : 3;
                            kw_v = kh_v;
                            stride_v = (n & 1) ? 2 : 1;
                            pad_v = (kh_v == 3) ? ((n >> 1) & 1) : 0;
                            oh_v = 1 + (n % 4);
                            ow_v = 1 + ((n*3) % 5);
                            pt_h = (oh_v < 2) ? oh_v : 2;
                            pt_w = (ow_v < 4) ? ow_v : 4;
                        end
                        20: begin
                            // Fixed convolution/data; only memory timing seed changes.
                            cin_v=13; cout_v=11; oh_v=3; ow_v=5;
                            kh_v=3; kw_v=3; stride_v=1; pad_v=1;
                            pt_h=2; pt_w=4; rgb_v=0; residency_v=0;
                            seed=2001;
                            stall_mode = 8 + (n % 4); // 10/25/50/75%
                        end
                        default: ;
                    endcase

                    run_e2e_conv_core(cin_v,cout_v,oh_v,ow_v,kh_v,kw_v,
                                      stride_v,pad_v,pt_h,pt_w,rgb_v,residency_v,
                                      seed,(idx==20)?(20000+n):seed,stall_mode,
                                      $sformatf("%s.run%0d",test_id,n),1,0);

                    if (idx == 16)
                        check1(dut.run_weight_residency_en,(cin_v<=512),
                               $sformatf("%s.run%0d.capacity_decision",test_id,n));
                    if (idx == 17) begin
                        // Qualify the actual extreme stimulus. The E2E Golden
                        // already checks resulting DSRAM bytes; these checks
                        // ensure its input memory and Bias weren't all mild.
                        check1((tb_input_pattern(0,0,0,seed) == 8'sd127) ||
                               (tb_input_pattern(0,0,0,seed) == -8'sd128),
                               1'b1,{test_id,".extreme_input_pattern"});
                        check1((tb_weight_pattern(0,0,0,0,seed) == 8'sd127) ||
                               (tb_weight_pattern(0,0,0,0,seed) == -8'sd128),
                               1'b1,{test_id,".extreme_weight_pattern"});
                        check32(u_dsram_model.mem[32'h18000>>2],32'h7FFF_FFFF,
                                {test_id,".extreme_positive_bias_present"});
                        check32(u_dsram_model.mem[(32'h18000+4)>>2],32'h8000_0000,
                                {test_id,".extreme_negative_bias_present"});
                        check32({26'd0,dut.run_requant_shift},32'd63,
                                {test_id,".extreme_shift_snapshot"});
                        check1(e2e_last_int8_pos_extreme_hits > 0,1'b1,
                               {test_id,".positive_INT8_operand_actually_used"});
                        check1(e2e_last_int8_neg_extreme_hits > 0,1'b1,
                               {test_id,".negative_INT8_operand_actually_used"});
                        check1(e2e_last_weight_pos_extreme_hits > 0,1'b1,
                               {test_id,".positive_weight_extreme_actually_used"});
                        check1(e2e_last_weight_neg_extreme_hits > 0,1'b1,
                               {test_id,".negative_weight_extreme_actually_used"});
                    end
                    if (idx == 18) begin
                        check32({26'd0,dut.run_requant_shift},32'd7,
                                {test_id,".half_rounding_shift_snapshot"});
                        check32({24'd0,tb_input_pattern(0,0,0,seed)},32'd127,
                                {test_id,".half_rounding_input"});
                        if (seed < 1900) begin
                            check32({24'd0,tb_weight_pattern(0,0,0,0,seed)},32'd127,
                                    {test_id,".positive_half_weight"});
                            check32(u_dsram_model.mem[32'h18000>>2],32'd191,
                                    {test_id,".positive_half_bias"});
                            check1(e2e_last_pos_half_round_hits > 0,1'b1,
                                   {test_id,".positive_exact_half_actually_processed"});
                            check1(e2e_last_pos_saturation_hits > 0,1'b1,
                                   {test_id,".positive_saturation_actually_processed"});
                        end else begin
                            check32({24'd0,tb_weight_pattern(0,0,0,0,seed)},32'd128,
                                    {test_id,".negative_half_weight_signed_byte"});
                            check32(u_dsram_model.mem[32'h18000>>2],-32'sd192,
                                    {test_id,".negative_half_bias"});
                            check1(e2e_last_neg_half_round_hits > 0,1'b1,
                                   {test_id,".negative_exact_half_actually_processed"});
                            check1(e2e_last_neg_saturation_hits > 0,1'b1,
                                   {test_id,".negative_saturation_actually_processed"});
                        end
                    end
                end
                finish_test(test_id);
                disable run_v8_case;
            end

            // Repeated-run recovery cases intentionally control reset policy.
            if (idx >= 21 && idx <= 25) begin
                reps = (idx == 21) ? 100 : 20;
                for (n=0; n<reps; n=n+1) begin
                    seed = 2100 + idx*37 + n;
                    cin_v=8; cout_v=8; oh_v=2; ow_v=4;
                    kh_v=1; kw_v=1; stride_v=1; pad_v=0;
                    pt_h=1; pt_w=4; rgb_v=0; residency_v=0;
                    stall_mode=0;

                    case (idx)
                        22: begin
                            if (n & 1) begin
                                cin_v=29; cout_v=19; oh_v=6; ow_v=9;
                                kh_v=3; kw_v=3; pad_v=1; pt_h=2; pt_w=4;
                            end else begin
                                cin_v=1; cout_v=1; oh_v=1; ow_v=1;
                                pt_h=1; pt_w=1;
                            end
                        end
                        23: begin
                            cin_v=16; cout_v=8; oh_v=2; ow_v=8;
                            residency_v = (n & 1) ? 0 : 1;
                        end
                        24: begin
                            cin_v=3; cout_v=8; oh_v=2; ow_v=4;
                            rgb_v = (n & 1) ? 0 : 1;
                        end
                        25: begin
                            cin_v=1+(seed%23); cout_v=1+((seed*3)%17);
                            oh_v=1+((seed*5)%4); ow_v=1+((seed*7)%7);
                            residency_v=seed&1;
                        end
                        default: ;
                    endcase

                    // V8.21-24: only the first run resets. V8.25: every run resets.
                    reset_before_run_v = (idx == 25) ? 1 : ((n == 0) ? 1 : 0);
                    run_e2e_conv_core(cin_v,cout_v,oh_v,ow_v,kh_v,kw_v,
                                      stride_v,pad_v,pt_h,pt_w,rgb_v,residency_v,
                                      seed,seed,stall_mode,$sformatf("%s.run%0d",test_id,n),
                                      reset_before_run_v,0);
                end
                finish_test(test_id);
                disable run_v8_case;
            end

            // Reset during four different active phases selected by seed&3.
            if (idx == 26) begin
                for (n=0; n<8; n=n+1) begin
                    seed = 2600 + n;
                    run_e2e_conv_core(16,16,4,8,1,1,1,0,2,4,0,0,
                                      2600,n,6,$sformatf("%s.phase%0d",test_id,n&3),1,0);
                end
                finish_test(test_id);
                disable run_v8_case;
            end

            // V8.1-V8.10: same non-trivial layer, only memory timing changes.
            stall_mode = 0;
            case (idx)
                1: stall_mode=0;
                2: stall_mode=8;   // 10%
                3: stall_mode=9;   // 25%
                4: stall_mode=10;  // 50%
                5: stall_mode=11;  // 75%
                6: stall_mode=2;   // long AR
                7: stall_mode=3;   // long R gap
                8: stall_mode=4;   // long AW
                9: stall_mode=7;   // long W
                10: stall_mode=12; // simultaneous 75% read/write backpressure
                default: stall_mode=0;
            endcase
            // Random-stall cases qualify their stimulus before declaring a
            // DUT failure.  A particular finite PRNG trace may contain no
            // requested stall, which is a TB stimulus miss rather than a DUT bug.
            stall_observed_v = 0;
            if ((idx >= 2 && idx <= 5) || idx == 10) begin
                for (attempt_v=0; attempt_v<4 && !stall_observed_v; attempt_v=attempt_v+1) begin
                    run_e2e_conv_core(13,11,3,5,3,3,1,1,2,4,0,0,
                                      800+idx,800+idx+attempt_v*97,stall_mode,
                                      $sformatf("%s.try%0d",test_id,attempt_v),1,0);
                    // Separate the percentage actually injected by the TB
                    // from DUT traffic-dependent stalls. These are distinct
                    // denominators; both must be exercised for a valid run.
                    requested_pct = ((idx == 2) ? 10 :
                                     (idx == 3) ? 25 :
                                     (idx == 4) ? 50 : 75);
                    observed_pct = (e2e_last_bp_gate_samples > 0) ?
                        (100 * e2e_last_bp_gate_blocked /
                         e2e_last_bp_gate_samples) : -1;
                    // Finite pseudo-random observation: percentage points,
                    // not a loose minimum disconnected from the testcase.
                    pct_tolerance = 15;
                    stall_observed_v =
                        (e2e_last_bp_gate_samples >= 200) &&
                        (observed_pct >= requested_pct - pct_tolerance) &&
                        (observed_pct <= requested_pct + pct_tolerance) &&
                        (e2e_last_stall_eligible_cycles >= 20) &&
                        (e2e_last_stall_blocked_cycles > 0);
                    if (idx == 10)
                        stall_observed_v = stall_observed_v &&
                            ((e2e_last_ar_stall_cycles + e2e_last_r_stall_cycles) > 0) &&
                            ((e2e_last_aw_stall_cycles + e2e_last_w_stall_cycles) > 0) &&
                            (e2e_last_simultaneous_rw_stall_cycles > 0);
                    $display("[TB][STIMULUS][%s] attempt=%0d requested=%0d%% gate-observed=%0d%% samples=%0d traffic-stalls=%0d/%0d qualified=%0d",
                             test_id,attempt_v,requested_pct,observed_pct,
                             e2e_last_bp_gate_samples,
                             e2e_last_stall_blocked_cycles,
                             e2e_last_stall_eligible_cycles,stall_observed_v);
                end
                if (!stall_observed_v)
                    $fatal(1,"[TB][STIMULUS][%s] requested random stall condition was not exercised after %0d attempts",
                           test_id,attempt_v);
            end else begin
                run_e2e_conv_core(13,11,3,5,3,3,1,1,2,4,0,0,
                                  800+idx,800+idx,stall_mode,test_id,1,0);
            end
            check1(dut.npu_done,1'b1,{test_id,".completed_under_stall"});
            finish_test(test_id);
        end
    endtask

    task run_v8_1_0_stall_baseline; run_v8_case(1, "V8.1"); endtask
    task run_v8_2_10_random_stall; run_v8_case(2, "V8.2"); endtask
    task run_v8_3_25_random_stall; run_v8_case(3, "V8.3"); endtask
    task run_v8_4_50_random_stall; run_v8_case(4, "V8.4"); endtask
    task run_v8_5_75_random_stall; run_v8_case(5, "V8.5"); endtask
    task run_v8_6_long_deterministic_ar_stall; run_v8_case(6, "V8.6"); endtask
    task run_v8_7_long_deterministic_r_gap; run_v8_case(7, "V8.7"); endtask
    task run_v8_8_long_deterministic_aw_stall; run_v8_case(8, "V8.8"); endtask
    task run_v8_9_long_deterministic_w_stall; run_v8_case(9, "V8.9"); endtask
    task run_v8_10_simultaneous_read_write_severe_stall; run_v8_case(10, "V8.10"); endtask
    task run_v8_11_100_constrained_random_convs; run_v8_case(11, "V8.11"); endtask
    task run_v8_12_500_constrained_random_convs; run_v8_case(12, "V8.12"); endtask
    task run_v8_13_1000_nightly_regression; run_v8_case(13, "V8.13"); endtask
    task run_v8_14_random_tail_biased_regression; run_v8_case(14, "V8.14"); endtask
    task run_v8_15_random_p_tile_boundary_biased; run_v8_case(15, "V8.15"); endtask
    task run_v8_16_random_residency_boundary_biased; run_v8_case(16, "V8.16"); endtask
    task run_v8_17_random_arithmetic_extreme_biased; run_v8_case(17, "V8.17"); endtask
    task run_v8_18_random_saturation_biased; run_v8_case(18, "V8.18"); endtask
    task run_v8_19_random_padding_stride_combos; run_v8_case(19, "V8.19"); endtask
    task run_v8_20_random_memory_timing_seed_sweep; run_v8_case(20, "V8.20"); endtask
    task run_v8_21_100_runs_without_reset; run_v8_case(21, "V8.21"); endtask
    task run_v8_22_alternating_tiny_large_layer; run_v8_case(22, "V8.22"); endtask
    task run_v8_23_alternating_residency_streaming; run_v8_case(23, "V8.23"); endtask
    task run_v8_24_alternating_rgb_native; run_v8_case(24, "V8.24"); endtask
    task run_v8_25_reset_between_random_runs; run_v8_case(25, "V8.25"); endtask
    task run_v8_26_reset_during_random_phase; run_v8_case(26, "V8.26"); endtask
    task run_v8_27_vgg16_conv1_1_rgb; run_v8_case(27, "V8.27"); endtask
    task run_v8_28_vgg16_conv3_1_native; run_v8_case(28, "V8.28"); endtask

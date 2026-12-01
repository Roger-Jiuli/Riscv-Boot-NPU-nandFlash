// V7 Directed end-to-end testcases
    task run_v7_case(input integer idx, input string test_id);
        integer cin_v, cout_v, oh_v, ow_v, kh_v, kw_v, stride_v, pad_v;
        integer pt_h, pt_w, rgb_v, residency_v;
        integer stream_weight_loads;
        integer resident_weight_loads;
        begin
            cin_v=8; cout_v=8; oh_v=2; ow_v=4; kh_v=1; kw_v=1;
            stride_v=1; pad_v=0; pt_h=2; pt_w=4; rgb_v=0; residency_v=0;
            case (idx)
                1: begin cin_v=1; cout_v=1; oh_v=1; ow_v=1; pt_h=1; pt_w=1; end
                2: begin cin_v=8; cout_v=8; oh_v=2; ow_v=4; end
                3: begin cin_v=16; cout_v=8; end
                4: begin cin_v=8; cout_v=16; end
                5: begin cin_v=16; cout_v=16; end
                6: cin_v=7;
                7: cin_v=9;
                8: cin_v=13;
                9: cout_v=5;
                10: cout_v=9;
                11: begin cin_v=13; cout_v=5; end
                12: begin cin_v=17; cout_v=13; end
                13: begin oh_v=1; ow_v=5; pt_h=1; pt_w=5; end
                14: begin oh_v=1; ow_v=8; pt_h=1; pt_w=8; end
                15: begin oh_v=1; ow_v=9; pt_h=1; pt_w=9; end
                16: begin oh_v=1; ow_v=31; pt_h=1; pt_w=31; end
                17: begin oh_v=4; ow_v=8; pt_h=4; pt_w=8; end
                18: begin oh_v=2; ow_v=8; pt_h=1; pt_w=8; end
                19: begin oh_v=4; ow_v=8; pt_h=2; pt_w=4; end
                20: begin oh_v=5; ow_v=1; pt_h=4; pt_w=1; end
                21: begin kh_v=3; kw_v=3; oh_v=2; ow_v=2; pt_h=2; pt_w=2; end
                22: begin kh_v=3; kw_v=3; pad_v=1; oh_v=2; ow_v=2; pt_h=2; pt_w=2; end
                23: begin kh_v=3; kw_v=3; pad_v=1; cin_v=13; oh_v=2; ow_v=3; pt_h=2; pt_w=3; end
                24: begin kh_v=3; kw_v=3; pad_v=1; cout_v=5; oh_v=2; ow_v=3; pt_h=2; pt_w=3; end
                25: begin kh_v=3; kw_v=3; pad_v=1; oh_v=2; ow_v=3; pt_h=2; pt_w=2; end
                26: begin kh_v=3; kw_v=3; pad_v=1; oh_v=4; ow_v=8; pt_h=2; pt_w=4; end
                27: begin kh_v=3; kw_v=3; pad_v=1; cin_v=16; cout_v=16; oh_v=4; ow_v=4; pt_h=2; pt_w=4; end
                28: begin stride_v=2; oh_v=2; ow_v=2; pt_h=2; pt_w=2; end
                29: begin kh_v=3; kw_v=3; stride_v=2; oh_v=2; ow_v=2; pt_h=2; pt_w=2; end
                30: begin kh_v=3; kw_v=3; stride_v=2; pad_v=1; oh_v=2; ow_v=2; pt_h=2; pt_w=2; end
                31: begin stride_v=2; oh_v=2; ow_v=3; pt_h=2; pt_w=2; end
                32: begin residency_v=1; cin_v=16; end
                33: begin residency_v=1; oh_v=4; ow_v=4; pt_h=2; pt_w=4; end
                34: begin residency_v=1; cout_v=16; end
                35: begin residency_v=1; kh_v=1; kw_v=1; cin_v=512; oh_v=1; ow_v=1; pt_h=1; pt_w=1; end
                36: begin residency_v=1; kh_v=1; kw_v=1; cin_v=520; oh_v=1; ow_v=1; pt_h=1; pt_w=1; end
                37: begin
                    // Equivalence must cross at least one P_TILE boundary so
                    // streaming reloads weights while residency actually reuses them.
                    residency_v=0; cin_v=16; oh_v=4; ow_v=8; pt_h=2; pt_w=4;
                end
                38: begin rgb_v=1; cin_v=3; oh_v=2; ow_v=2; pt_h=2; pt_w=2; end
                39: begin rgb_v=1; cin_v=3; kh_v=3; kw_v=3; pad_v=1; oh_v=2; ow_v=2; pt_h=2; pt_w=2; end
                40: begin rgb_v=1; cin_v=3; oh_v=4; ow_v=4; pt_h=2; pt_w=4; end
                41: begin rgb_v=1; cin_v=3; cout_v=5; oh_v=2; ow_v=2; pt_h=2; pt_w=2; end
                42: begin kh_v=3; kw_v=3; pad_v=1; cin_v=16; cout_v=16; oh_v=4; ow_v=8; pt_h=2; pt_w=4; end
                43: begin residency_v=1; kh_v=3; kw_v=3; pad_v=1; cin_v=16; cout_v=16; oh_v=4; ow_v=8; pt_h=2; pt_w=4; end
                44: begin kh_v=3; kw_v=3; pad_v=1; cin_v=13; cout_v=13; oh_v=3; ow_v=5; pt_h=2; pt_w=4; end
                45: begin kh_v=3; kw_v=3; pad_v=1; oh_v=4; ow_v=4; pt_h=2; pt_w=4; end
                46: begin kh_v=3; kw_v=3; pad_v=1; cin_v=17; cout_v=13; oh_v=4; ow_v=8; pt_h=2; pt_w=4; end
                47: begin residency_v=1; kh_v=3; kw_v=3; pad_v=1; cin_v=17; cout_v=13; oh_v=4; ow_v=8; pt_h=2; pt_w=4; end
            endcase
            if (idx == 37) begin
                run_e2e_conv_core(cin_v,cout_v,oh_v,ow_v,kh_v,kw_v,stride_v,pad_v,
                                  pt_h,pt_w,rgb_v,0,7,7,0,{test_id,".streaming"},1,0);
                stream_weight_loads = e2e_last_weight_load_entries;
                check1(e2e_last_tile_entries > 1,1'b1,{test_id,".streaming_multiple_ptiles"});

                run_e2e_conv_core(cin_v,cout_v,oh_v,ow_v,kh_v,kw_v,stride_v,pad_v,
                                  pt_h,pt_w,rgb_v,1,7,7,0,{test_id,".residency"},1,0);
                resident_weight_loads = e2e_last_weight_load_entries;
                check1(dut.run_weight_residency_en,1'b1,{test_id,".residency_run_selected"});
                check1(e2e_last_tile_entries > 1,1'b1,{test_id,".residency_multiple_ptiles"});
                check1(resident_weight_loads < stream_weight_loads,1'b1,
                       {test_id,".residency_reuses_weights_across_ptiles"});
            end else begin
                run_e2e_conv_core(cin_v,cout_v,oh_v,ow_v,kh_v,kw_v,stride_v,pad_v,
                                  pt_h,pt_w,rgb_v,residency_v,idx,idx,
                                  (idx==46)?7:0,test_id,1,0);
                if (idx == 35)
                    check1(dut.run_weight_residency_en,1'b1,{test_id,".exact_capacity_residency"});
                if (idx == 36)
                    check1(dut.run_weight_residency_en,1'b0,{test_id,".over_capacity_fallback"});
                if (idx == 46) begin
                    check1(e2e_last_compute_store_overlap_count > 0,1'b1,
                           {test_id,".compute_store_overlap_observed"});
                    check1(e2e_last_pp_store_overlap_count > 0,1'b1,
                           {test_id,".postprocess_store_overlap_observed"});
                end
                if (idx == 47) begin
                    check1(e2e_last_tile_entries > 1,1'b1,{test_id,".multiple_tiles"});
                    check1(e2e_last_compute_launches > e2e_last_tile_entries,1'b1,
                           {test_id,".multiple_cblocks"});
                    check1(e2e_last_store_starts > 1,1'b1,{test_id,".multiple_stores"});
                end
            end
            finish_test(test_id);
        end
    endtask

    task run_v7_1_k1_cin_eq_1_cout_eq_1_p_eq_1;
        run_v7_case(1, "V7.1");
    endtask

    task run_v7_2_k1_cin_eq_8_cout_eq_8_single_p_tile;
        run_v7_case(2, "V7.2");
    endtask

    task run_v7_3_k1_cin_eq_16_cout_eq_8_multi_c_block;
        run_v7_case(3, "V7.3");
    endtask

    task run_v7_4_k1_cin_eq_8_cout_eq_16_multi_oc_tile;
        run_v7_case(4, "V7.4");
    endtask

    task run_v7_5_k1_cin_eq_16_cout_eq_16;
        run_v7_case(5, "V7.5");
    endtask

    task run_v7_6_cin_eq_7;
        run_v7_case(6, "V7.6");
    endtask

    task run_v7_7_cin_eq_9;
        run_v7_case(7, "V7.7");
    endtask

    task run_v7_8_cin_eq_13;
        run_v7_case(8, "V7.8");
    endtask

    task run_v7_9_cout_eq_5;
        run_v7_case(9, "V7.9");
    endtask

    task run_v7_10_cout_eq_9;
        run_v7_case(10, "V7.10");
    endtask

    task run_v7_11_cin_eq_13_cout_eq_5;
        run_v7_case(11, "V7.11");
    endtask

    task run_v7_12_cin_eq_17_cout_eq_13;
        run_v7_case(12, "V7.12");
    endtask

    task run_v7_13_p_count_8;
        run_v7_case(13, "V7.13");
    endtask

    task run_v7_14_p_count_eq_8;
        run_v7_case(14, "V7.14");
    endtask

    task run_v7_15_p_count_eq_9;
        run_v7_case(15, "V7.15");
    endtask

    task run_v7_16_p_count_eq_31;
        run_v7_case(16, "V7.16");
    endtask

    task run_v7_17_p_count_eq_32;
        run_v7_case(17, "V7.17");
    endtask

    task run_v7_18_two_p_tile;
        run_v7_case(18, "V7.18");
    endtask

    task run_v7_19_3_p_tile;
        run_v7_case(19, "V7.19");
    endtask

    task run_v7_20_tiny_last_p_tile;
        run_v7_case(20, "V7.20");
    endtask

    task run_v7_21_k3_no_padding;
        run_v7_case(21, "V7.21");
    endtask

    task run_v7_22_k3_pad_eq_1;
        run_v7_case(22, "V7.22");
    endtask

    task run_v7_23_k3_ic_tail;
        run_v7_case(23, "V7.23");
    endtask

    task run_v7_24_k3_oc_tail;
        run_v7_case(24, "V7.24");
    endtask

    task run_v7_25_k3_p_tail;
        run_v7_case(25, "V7.25");
    endtask

    task run_v7_26_k3_multi_p_tile;
        run_v7_case(26, "V7.26");
    endtask

    task run_v7_27_k3_multi_c_block_multi_oc_tile;
        run_v7_case(27, "V7.27");
    endtask

    task run_v7_28_k1_stride2;
        run_v7_case(28, "V7.28");
    endtask

    task run_v7_29_k3_stride2_no_pad;
        run_v7_case(29, "V7.29");
    endtask

    task run_v7_30_k3_stride2_pad1;
        run_v7_case(30, "V7.30");
    endtask

    task run_v7_31_stride2_p_tail;
        run_v7_case(31, "V7.31");
    endtask

    task run_v7_32_residency_on_2_c_block;
        run_v7_case(32, "V7.32");
    endtask

    task run_v7_33_residency_on_multi_p_tile;
        run_v7_case(33, "V7.33");
    endtask

    task run_v7_34_residency_on_multi_oc_tile;
        run_v7_case(34, "V7.34");
    endtask

    task run_v7_35_residency_exact_capacity;
        run_v7_case(35, "V7.35");
    endtask

    task run_v7_36_residency_just_over_capacity;
        run_v7_case(36, "V7.36");
    endtask

    task run_v7_37_streaming_vs_residency_equivalence;
        run_v7_case(37, "V7.37");
    endtask

    task run_v7_38_rgb888_k1;
        run_v7_case(38, "V7.38");
    endtask

    task run_v7_39_rgb888_k3_pad1;
        run_v7_case(39, "V7.39");
    endtask

    task run_v7_40_rgb888_multi_p_tile;
        run_v7_case(40, "V7.40");
    endtask

    task run_v7_41_rgb888_cout_tail;
        run_v7_case(41, "V7.41");
    endtask

    task run_v7_42_multi_p_tile_multi_c_block_multi_oc_tile;
        run_v7_case(42, "V7.42");
    endtask

    task run_v7_43_full_multi_dim_residency;
        run_v7_case(43, "V7.43");
    endtask

    task run_v7_44_full_multi_dim_ic_oc_tail;
        run_v7_case(44, "V7.44");
    endtask

    task run_v7_45_full_multi_dim_padding;
        run_v7_case(45, "V7.45");
    endtask

    task run_v7_46_full_multi_dim_store_overlap;
        run_v7_case(46, "V7.46");
    endtask

    task run_v7_47_maximum_complexity_directed_case;
        run_v7_case(47, "V7.47");
    endtask


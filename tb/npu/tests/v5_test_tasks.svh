// V5 Controller scheduling / concurrency testcases
    task run_v5_case(input integer idx, input string test_id);
        integer cin_v;
        integer cout_v;
        integer oh_v;
        integer ow_v;
        integer pt_h;
        integer pt_w;
        integer residency_v;
        integer stall_mode_v;
        begin
            $display("[TEST][%s] Controller / Scheduling", test_id);

            // V5.1-V5.5 inject only completion events while the real
            // Controller FSM advances naturally. No main_state force is used.
            if (idx >= 1 && idx <= 5) begin
                tb_reset_clean();
                // These five cases verify Controller sticky/join semantics only.
                // Keep the real workers/sequencer idle so injected done pulses
                // cannot race a still-active lower-level transaction.
                force dut.bias_load_start = 1'b0;
                force dut.input_load_start = 1'b0;
                force dut.weight_load_start = 1'b0;
                force dut.compute_start = 1'b0;
                begin_minimal_job(16'd16,16'd8,32'h1000_0000,32'd1);
                accept_bias_stage();
                accept_input_stage();
                accept_weight_stage();
                wait_main_state(dut.u_npu_controller.MAIN_RUN_PREFETCH_INPUT,100,
                                {test_id," prefetch input"});

                if (idx == 1 || idx == 4) begin
                    force dut.compute_done = 1'b1;
                    @(posedge clk); #1 force dut.compute_done = 1'b0;
                    check1(dut.u_npu_controller.compute_done_seen_q,1'b1,
                           {test_id,".early_compute_captured"});
                    repeat ((idx == 4) ? 12 : 3) begin
                        @(posedge clk); #1;
                        check32({28'd0,dut.u_npu_controller.main_state_q},
                                dut.u_npu_controller.MAIN_RUN_PREFETCH_INPUT,
                                {test_id,".real_wait_for_input_prefetch"});
                        check1(dut.u_npu_controller.compute_done_seen_q,1'b1,
                               {test_id,".early_compute_retained"});
                    end
                    force dut.input_load_done = 1'b1;
                    @(posedge clk); #1 force dut.input_load_done = 1'b0;
                    wait_main_state(dut.u_npu_controller.MAIN_RUN_PREFETCH_WEIGHT,100,
                                    {test_id," weight prefetch"});
                    force dut.weight_load_done = 1'b1;
                    @(posedge clk); #1 force dut.weight_load_done = 1'b0;
                    wait_main_state(dut.u_npu_controller.MAIN_RUN_LAUNCH,20,
                                    {test_id," join advances"});
                end else begin
                    force dut.input_load_done = 1'b1;
                    @(posedge clk); #1 force dut.input_load_done = 1'b0;
                    wait_main_state(dut.u_npu_controller.MAIN_RUN_PREFETCH_WEIGHT,100,
                                    {test_id," weight prefetch"});
                    if (idx == 3) begin
                        force dut.weight_load_done = 1'b1;
                        force dut.compute_done = 1'b1;
                        @(posedge clk); #1;
                        force dut.weight_load_done = 1'b0;
                        force dut.compute_done = 1'b0;
                        wait_main_state(dut.u_npu_controller.MAIN_RUN_LAUNCH,8,
                                        {test_id," same-cycle join advances"});
                    end else begin
                        force dut.weight_load_done = 1'b1;
                        @(posedge clk); #1 force dut.weight_load_done = 1'b0;
                        wait_main_state(dut.u_npu_controller.MAIN_RUN_WAIT,20,
                                        {test_id," real compute wait"});
                        check1(dut.u_npu_controller.prefetch_done_seen_q,1'b1,
                               {test_id,".early_prefetch_captured"});
                        repeat ((idx == 5) ? 12 : 3) begin
                            @(posedge clk); #1;
                            check32({28'd0,dut.u_npu_controller.main_state_q},
                                    dut.u_npu_controller.MAIN_RUN_WAIT,
                                    {test_id,".real_wait_for_compute"});
                            check1(dut.u_npu_controller.prefetch_done_seen_q,1'b1,
                                   {test_id,".early_prefetch_retained"});
                        end
                        force dut.compute_done = 1'b1;
                        @(posedge clk); #1 force dut.compute_done = 1'b0;
                        wait_main_state(dut.u_npu_controller.MAIN_RUN_LAUNCH,20,
                                        {test_id," join advances"});
                    end
                end
                u_reset_driver.assert_reset(3);
                release dut.bias_load_start;
                release dut.input_load_start;
                release dut.weight_load_start;
                release dut.compute_start;
                release_all_stage_done();
                u_reset_driver.release_reset();
                finish_test(test_id);
            end else if (idx == 6) begin
                run_npu_schedule_probe(16,8,1,8,1,1,1,0,1,4,0,1,
                                  506,506,0,test_id,1,0);
                check32(e2e_last_input_load_entries,32'd4,{test_id,".four_input_prefetches"});
                check32(e2e_last_weight_load_entries,32'd2,{test_id,".weights_only_first_ptile"});
                check1(e2e_last_input_load_entries > e2e_last_weight_load_entries,1'b1,
                       {test_id,".input_only_prefetch_observed"});
                finish_test(test_id);
            end else if (idx == 7) begin
                run_npu_schedule_probe(16,8,1,4,1,1,1,0,1,4,0,0,
                                  507,507,0,test_id,1,0);
                check32(e2e_last_input_load_entries,32'd2,{test_id,".two_input_prefetches"});
                check32(e2e_last_weight_load_entries,32'd2,{test_id,".two_weight_prefetches"});
                check32(e2e_last_input_load_dones,32'd2,{test_id,".input_prefetches_completed"});
                check32(e2e_last_weight_load_dones,32'd2,{test_id,".weight_prefetches_completed"});
                finish_test(test_id);
            end else begin
                // V5.8-V5.29 run the actual controller, workers, buffers and
                // datapath.  The shared E2E core independently checks tile/OC
                // context progression, load/compute/store counts, bank parity,
                // store snapshot stability and final numerical output.
                cin_v = 8;
                cout_v = 8;
                oh_v = 2;
                ow_v = 4;
                pt_h = 2;
                pt_w = 4;
                residency_v = 0;
                stall_mode_v = 0;

                case (idx)
                    8: begin cin_v=16; oh_v=4; ow_v=8; pt_h=2; pt_w=4; residency_v=1; end
                    9: begin cin_v=16; oh_v=2; ow_v=4; pt_h=2; pt_w=4; end
                    10: begin cin_v=8; oh_v=2; ow_v=4; pt_h=2; pt_w=4; end
                    11: begin cin_v=16; oh_v=2; ow_v=4; pt_h=2; pt_w=4; end
                    12: begin cin_v=16; end
                    13: begin cin_v=24; end
                    14: begin cin_v=32; end
                    15: begin cin_v=32; oh_v=4; ow_v=8; pt_h=2; pt_w=4; residency_v=1; end
                    16: begin oh_v=2; ow_v=4; pt_h=2; pt_w=4; end
                    17: begin oh_v=2; ow_v=8; pt_h=2; pt_w=4; end
                    18: begin oh_v=4; ow_v=8; pt_h=2; pt_w=4; end
                    19: begin cout_v=8; end
                    20: begin cout_v=16; end
                    21: begin cout_v=16; oh_v=4; ow_v=8; pt_h=2; pt_w=4; end
                    22: begin oh_v=3; ow_v=5; pt_h=2; pt_w=4; end
                    23: begin cout_v=13; end
                    24: begin oh_v=4; ow_v=8; pt_h=2; pt_w=4; stall_mode_v=7; end
                    25: begin cin_v=16; oh_v=4; ow_v=8; pt_h=2; pt_w=4; stall_mode_v=7; end
                    26: begin cin_v=16; cout_v=16; oh_v=4; ow_v=8; pt_h=2; pt_w=4; stall_mode_v=7; end
                    27: begin oh_v=6; ow_v=8; pt_h=2; pt_w=4; stall_mode_v=7; end
                    28: begin oh_v=6; ow_v=8; pt_h=2; pt_w=4; stall_mode_v=7; end
                    29: begin cout_v=16; oh_v=4; ow_v=8; pt_h=2; pt_w=4; stall_mode_v=7; end
                    default: ;
                endcase

                run_npu_schedule_probe(cin_v,cout_v,oh_v,ow_v,1,1,1,0,
                                  pt_h,pt_w,0,residency_v,500+idx,500+idx,stall_mode_v,
                                  test_id,1,0);

                if (idx == 8)
                    check32(e2e_last_weight_load_entries,32'd2,
                            {test_id,".resident_weights_loaded_once"});
                if (idx >= 12 && idx <= 15)
                    check1(e2e_last_compute_launches == ((idx == 15)?16:(idx-10)),1'b1,
                           {test_id,".multiple_cblock_launches_observed"});
                if (idx == 17)
                    check32(e2e_last_tile_entries,32'd2,{test_id,".two_ptiles_exact"});
                if (idx == 18)
                    check32(e2e_last_tile_entries,32'd4,{test_id,".multiple_ptiles_exact"});
                if (idx == 19)
                    check32(e2e_last_tile_entries,32'd1,{test_id,".single_octile_single_ptile"});
                if (idx == 20)
                    check32(e2e_last_tile_entries,32'd2,{test_id,".two_octiles_exact"});
                if (idx == 21)
                    check32(e2e_last_tile_entries,32'd8,{test_id,".nested_ptile_octile_exact"});
                if (idx == 24)
                    check1(e2e_last_pp_store_overlap_count > 0,1'b1,
                           {test_id,".postprocess_store_FSM_overlap_observed"});
                if (idx == 25)
                    check1(e2e_last_compute_store_overlap_count > 0,1'b1,
                           {test_id,".compute_store_FSM_overlap_observed"});
                if (idx == 26)
                    check1(e2e_last_load_compute_store_overlap_count > 0,1'b1,
                           {test_id,".load_compute_store_FSM_overlap_observed"});
                if (idx == 27) begin
                    check1(e2e_last_w_stall_cycles > 0,1'b1,
                           {test_id,".store_was_actually_throttled"});
                    check1(e2e_last_compute_store_overlap_count > 0,1'b1,
                           {test_id,".compute_progressed_while_store_slow"});
                    check1(e2e_last_full_obuf_wait_count > 0,1'b1,
                           {test_id,".slow_store_fills_both_banks"});
                end
                if (idx == 28) begin
                    check1(e2e_last_full_obuf_wait_count > 0,1'b1,
                           {test_id,".no_free_obuf_observed"});
                end
                if (idx == 29)
                    check1(e2e_last_distinct_store_contexts > 1,1'b1,
                           {test_id,".multiple_distinct_store_contexts"});

                finish_test(test_id);
            end
        end
    endtask

    // ------------------------------------------------------------
    // V6: Requantization Golden checks on the actual Requant Unit.
    // ------------------------------------------------------------
    task run_v5_1_compute_first;
        run_v5_case(1, "V5.1");
    endtask

    task run_v5_2_prefetch_first;
        run_v5_case(2, "V5.2");
    endtask

    task run_v5_3_same_cycle_done;
        run_v5_case(3, "V5.3");
    endtask

    task run_v5_4_compute_much_earlier;
        run_v5_case(4, "V5.4");
    endtask

    task run_v5_5_prefetch_much_earlier;
        run_v5_case(5, "V5.5");
    endtask

    task run_v5_6_input_only_prefetch;
        run_v5_case(6, "V5.6");
    endtask

    task run_v5_7_input_weight_prefetch;
        run_v5_case(7, "V5.7");
    endtask

    task run_v5_8_residency_skip_weight;
        run_v5_case(8, "V5.8");
    endtask

    task run_v5_9_last_c_block_no_prefetch;
        run_v5_case(9, "V5.9");
    endtask

    task run_v5_10_first_c_block_prefill;
        run_v5_case(10, "V5.10");
    endtask

    task run_v5_11_prefill_weight_after_input;
        run_v5_case(11, "V5.11");
    endtask

    task run_v5_12_2_c_block_ping_pong;
        run_v5_case(12, "V5.12");
    endtask

    task run_v5_13_3_c_block_ping_pong;
        run_v5_case(13, "V5.13");
    endtask

    task run_v5_14_4_c_block_ping_pong;
        run_v5_case(14, "V5.14");
    endtask

    task run_v5_15_residency_ping_pong_selection;
        run_v5_case(15, "V5.15");
    endtask

    task run_v5_16_single_p_tile;
        run_v5_case(16, "V5.16");
    endtask

    task run_v5_17_two_p_tile;
        run_v5_case(17, "V5.17");
    endtask

    task run_v5_18_multiple_p_tile;
        run_v5_case(18, "V5.18");
    endtask

    task run_v5_19_single_oc_tile;
        run_v5_case(19, "V5.19");
    endtask

    task run_v5_20_multiple_oc_tile;
        run_v5_case(20, "V5.20");
    endtask

    task run_v5_21_p_tile_x_oc_tile_nested_loop;
        run_v5_case(21, "V5.21");
    endtask

    task run_v5_22_last_p_tile_tail;
        run_v5_case(22, "V5.22");
    endtask

    task run_v5_23_last_oc_tile_tail;
        run_v5_case(23, "V5.23");
    endtask

    task run_v5_24_pp_while_previous_store;
        run_v5_case(24, "V5.24");
    endtask

    task run_v5_25_compute_while_store;
        run_v5_case(25, "V5.25");
    endtask

    task run_v5_26_load_compute_store_concurrent;
        run_v5_case(26, "V5.26");
    endtask

    task run_v5_27_store_slower_than_compute;
        run_v5_case(27, "V5.27");
    endtask

    task run_v5_28_no_free_obuf;
        run_v5_case(28, "V5.28");
    endtask

    task run_v5_29_store_bank_context_stable;
        run_v5_case(29, "V5.29");
    endtask


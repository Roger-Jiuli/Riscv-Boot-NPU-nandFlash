// V3 phase-scoped integration dispatcher. Uses a real read/write worker and
// independently checked buffer addresses, but never depends on final DSRAM
// convolution Golden. More complex multi-tile/ownership cases observe the
// complete controller schedule; elementary Load cases end at the load boundary.
task run_v3_stage_probe(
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
    integer case_idx;
begin
    if ($sscanf(test_id,"V3.%d",case_idx) != 1)
        $fatal(1,"[V3][PROBE] invalid testcase ID %s",test_id);
    if ((case_idx >= 27 && case_idx <= 30) ||
        (case_idx >= 36 && case_idx <= 38) || case_idx == 25)
        run_npu_schedule_probe(cin_v,cout_v,oh_v,ow_v,kh_v,kw_v,
            stride_v,pad_v,pt_h,pt_w,rgb_v,residency_v,
            seed_v,timing_seed_v,random_stall_v,test_id,
            reset_before_run_v,finish_after_run_v);
    else if (case_idx == 10 || case_idx == 31)
        // P-tail read and invalid-OC MAC masking must reach real Compute.
        run_npu_compute_probe(cin_v,cout_v,oh_v,ow_v,kh_v,kw_v,
            stride_v,pad_v,pt_h,pt_w,rgb_v,residency_v,
            seed_v,timing_seed_v,random_stall_v,test_id,
            reset_before_run_v,finish_after_run_v);
    else
        run_npu_load_probe(cin_v,cout_v,oh_v,ow_v,kh_v,kw_v,
            stride_v,pad_v,pt_h,pt_w,rgb_v,residency_v,
            seed_v,timing_seed_v,random_stall_v,test_id,
            reset_before_run_v,finish_after_run_v);
end
endtask

// V3 AddrGen / Buffer / Layout testcases
    task run_v3_case(input integer idx, input string test_id);
        integer b;
        logic [31:0] datum;
        logic [31:0] expected_addr;
        logic [31:0] base_v;
        logic [7:0] valid_mask_v;
        logic [31:0] expected_low_v;
        logic [31:0] expected_high_v;
        integer write_count;
        integer expected_writes;
        integer seed_local;
        // Static task-local loop counters (safe for force RHS references).
        integer ic_i, kh_i, kw_i, cb_i;
        begin
            $display("[TEST][%s] AddrGen / Buffer / Layout", test_id);
            tb_reset_clean();

            // Second-round strengthening: these cases must observe writes
            // produced by the real Input/Weight load path, never self-write a
            // buffer port and then merely read the same value back.
            if (idx == 4 || idx == 5 || idx == 6 || idx == 7 || idx == 8 ||
                (idx >= 12 && idx <= 16) || idx == 22) begin
                seed_local = 300 + idx;

                if (idx == 4 || idx == 5) begin
                    run_v3_stage_probe(8,8,1,1,1,1,1,0,1,1,0,0,
                                      seed_local,seed_local,0,test_id,1,0);
                    expected_low_v = {tb_input_pattern(0,0,3,seed_local),
                                      tb_input_pattern(0,0,2,seed_local),
                                      tb_input_pattern(0,0,1,seed_local),
                                      tb_input_pattern(0,0,0,seed_local)};
                    expected_high_v = {tb_input_pattern(0,0,7,seed_local),
                                       tb_input_pattern(0,0,6,seed_local),
                                       tb_input_pattern(0,0,5,seed_local),
                                       tb_input_pattern(0,0,4,seed_local)};
                    check32(e2e_ibuf_entry_count,32'd1,{test_id,".one_logical_entry"});
                    if (idx == 4) begin
                        // V3.4: prove exactly one logical entry lands at the
                        // expected physical bank/address through the real load path.
                        check32({29'd0,e2e_ibuf_entry_bank[0]},32'd0,{test_id,".entry_bank0"});
                        check32({26'd0,e2e_ibuf_entry_addr[0]},32'd0,{test_id,".entry_addr0"});
                    end else begin
                        // V3.5: isolate the low/high-half and IC-byte ordering.
                        check32(e2e_ibuf_entry_low[0],expected_low_v,{test_id,".low32_from_real_load"});
                        check32(e2e_ibuf_entry_high[0],expected_high_v,{test_id,".high32_from_real_load"});
                        for (b=0; b<4; b=b+1) begin
                            check32((e2e_ibuf_entry_low[0] >> (b*8)) & 32'h0000_00FF,
                                    {24'd0,tb_input_pattern(0,0,b,seed_local)},
                                    $sformatf("%s.low_lane%0d",test_id,b));
                            check32((e2e_ibuf_entry_high[0] >> (b*8)) & 32'h0000_00FF,
                                    {24'd0,tb_input_pattern(0,0,b+4,seed_local)},
                                    $sformatf("%s.high_lane%0d",test_id,b+4));
                        end
                    end
                end else if (idx == 6) begin
                    run_v3_stage_probe(8,8,1,8,1,1,1,0,1,8,0,0,
                                      seed_local,seed_local,0,test_id,1,0);
                    check32(e2e_ibuf_entry_count,32'd8,{test_id,".eight_logical_entries"});
                    for (b=0; b<8; b=b+1) begin
                        check32({29'd0,e2e_ibuf_entry_bank[b]},b,
                                $sformatf("%s.entry%0d_bank",test_id,b));
                        check32({26'd0,e2e_ibuf_entry_addr[b]},32'd0,
                                $sformatf("%s.entry%0d_row0_addr",test_id,b));
                    end
                end else if (idx == 7 || idx == 8) begin
                    run_v3_stage_probe(8,8,2,8,1,1,1,0,2,8,0,0,
                                      seed_local,seed_local,0,test_id,1,0);
                    check32(e2e_ibuf_entry_count,32'd16,{test_id,".two_rows_16_entries"});
                    for (b=0; b<8; b=b+1) begin
                        check32({29'd0,e2e_ibuf_entry_bank[b]},b,
                                $sformatf("%s.row0_bank%0d",test_id,b));
                        check32({29'd0,e2e_ibuf_entry_bank[8+b]},b,
                                $sformatf("%s.row1_bank%0d",test_id,b));
                        check32({26'd0,e2e_ibuf_entry_addr[b]},32'd0,
                                $sformatf("%s.row0_addr_bank%0d",test_id,b));
                        check32({26'd0,e2e_ibuf_entry_addr[8+b]},32'd2,
                                $sformatf("%s.row1_addr_bank%0d",test_id,b));
                        if (idx == 7) begin
                            // V7: G0 is implicit zero.  Slot 0 holds G1,
                            // captured before Input Union Row 1 begins.
                            check32({27'd0,dut.u_input_buffer.group_boundary[0][b][0]},32'd1,
                                    $sformatf("%s.meta_G1_bank%0d",test_id,b));
                        end
                    end
                end else if (idx >= 12 && idx <= 16) begin
                    // 1x1 output, K3/P1 creates a 3x3 Input Union: only entry
                    // 4 is real, all surrounding entries are local padding.
                    run_v3_stage_probe(8,8,1,1,3,3,1,1,1,1,0,0,
                                      seed_local,seed_local,0,test_id,1,0);
                    check32(e2e_ibuf_entry_count,32'd9,{test_id,".padding_union_3x3"});
                    expected_low_v = {tb_input_pattern(0,0,3,seed_local),
                                      tb_input_pattern(0,0,2,seed_local),
                                      tb_input_pattern(0,0,1,seed_local),
                                      tb_input_pattern(0,0,0,seed_local)};
                    expected_high_v = {tb_input_pattern(0,0,7,seed_local),
                                       tb_input_pattern(0,0,6,seed_local),
                                       tb_input_pattern(0,0,5,seed_local),
                                       tb_input_pattern(0,0,4,seed_local)};
                    check32(e2e_ibuf_entry_low[4],expected_low_v,{test_id,".center_real_low"});
                    check32(e2e_ibuf_entry_high[4],expected_high_v,{test_id,".center_real_high"});
                    for (b=0; b<9; b=b+1) begin
                        if (((idx == 12) && (b <= 2)) ||
                            ((idx == 13) && (b >= 6)) ||
                            ((idx == 14) && ((b == 0) || (b == 3) || (b == 6))) ||
                            ((idx == 15) && ((b == 2) || (b == 5) || (b == 8))) ||
                            ((idx == 16) && ((b == 0) || (b == 2) || (b == 6) || (b == 8)))) begin
                            check32(e2e_ibuf_entry_low[b],32'd0,
                                    $sformatf("%s.padding_entry%0d_low_zero",test_id,b));
                            check32(e2e_ibuf_entry_high[b],32'd0,
                                    $sformatf("%s.padding_entry%0d_high_zero",test_id,b));
                        end
                    end
                end else begin
                    run_v3_stage_probe(8,8,1,1,1,1,1,0,1,1,0,0,
                                      seed_local,seed_local,0,test_id,1,0);
                    check32({24'd0,e2e_first_wbuf_bank_we},32'hFF,
                            {test_id,".real_weight_write_all_oc_banks"});
                    for (b=0; b<8; b=b+1)
                        check32({24'd0,e2e_first_wbuf_data[b]},
                                {24'd0,tb_weight_pattern(0,0,0,b,seed_local)},
                                $sformatf("%s.oc_bank%0d_first_weight",test_id,b));
                end
                // Padding direction cases also need the directed AddrGen boundary
                // checks below; reset only for those cases so their force-driven
                // stimulus cannot race an autonomous Controller transaction.
                if (idx >= 12 && idx <= 16)
                    tb_reset_clean();
                if (!(idx >= 12 && idx <= 16)) begin
                    finish_test(test_id);
                    disable run_v3_case;
                end
            end

            // V3.32 is an OBUF single-entry write test, NOT a convolution.
            // Drive the real Requant Unit from a deterministic PSUM/Bias image
            // and verify the actual OBUF write address/data + stored entry.
            if (idx == 32) begin : v3_32_obuf_directed
                integer observed_writes;
                observed_writes = 0;
                force dut.current_p_tile_h = 16'd1;
                force dut.current_p_tile_w = 16'd1;
                force dut.postprocess_obuf_bank = 1'b0;
                force dut.oc_valid_mask = 8'hFF;
                force dut.run_requant_mul = 32'sd1;
                force dut.run_requant_shift = 6'd0;
                force dut.post_psum[0] = 32'sd11;
                force dut.post_psum[1] = 32'sd12;
                force dut.post_psum[2] = 32'sd13;
                force dut.post_psum[3] = 32'sd14;
                force dut.post_psum[4] = 32'sd15;
                force dut.post_psum[5] = 32'sd16;
                force dut.post_psum[6] = 32'sd17;
                force dut.post_psum[7] = 32'sd18;
                force dut.bias_data[0] = 32'sd0;
                force dut.bias_data[1] = 32'sd0;
                force dut.bias_data[2] = 32'sd0;
                force dut.bias_data[3] = 32'sd0;
                force dut.bias_data[4] = 32'sd0;
                force dut.bias_data[5] = 32'sd0;
                force dut.bias_data[6] = 32'sd0;
                force dut.bias_data[7] = 32'sd0;
                @(negedge clk);
                force dut.postprocess_start = 1'b1;
                @(posedge clk); #1;
                force dut.postprocess_start = 1'b0;
                for (integer tick=0; tick<100; tick++) begin
                    @(negedge clk);
                    if (dut.obuf_we) begin
                        observed_writes++;
                        check1(dut.obuf_wbank,1'b0,{test_id,".expected_obuf_set"});
                        check32({27'd0,dut.obuf_waddr},32'd0,
                                {test_id,".expected_obuf_addr"});
                        check32(dut.obuf_wdata,32'h0E0D_0C0B,
                                {test_id,".low_byte_order"});
                        check32(dut.obuf_wdata[63:32],32'h1211_100F,
                                {test_id,".high_byte_order"});
                    end
                    if (dut.postprocess_done) break;
                end
                check32(observed_writes,32'd1,{test_id,".one_obuf_write"});
                @(posedge clk); #1;
                check32(dut.u_output_buffer.g_obuf_bank[0].u_data_sram.mem[0][31:0],32'h0E0D_0C0B,
                        {test_id,".physical_obuf_low"});
                check32(dut.u_output_buffer.g_obuf_bank[0].u_data_sram.mem[0][63:32],32'h1211_100F,
                        {test_id,".physical_obuf_high"});
                release dut.current_p_tile_h; release dut.current_p_tile_w;
                release dut.postprocess_obuf_bank; release dut.oc_valid_mask;
                release dut.run_requant_mul; release dut.run_requant_shift;
                release dut.post_psum[0]; release dut.post_psum[1];
                release dut.post_psum[2]; release dut.post_psum[3];
                release dut.post_psum[4]; release dut.post_psum[5];
                release dut.post_psum[6]; release dut.post_psum[7];
                release dut.bias_data[0]; release dut.bias_data[1];
                release dut.bias_data[2]; release dut.bias_data[3];
                release dut.bias_data[4]; release dut.bias_data[5];
                release dut.bias_data[6]; release dut.bias_data[7];
                release dut.postprocess_start;
                finish_test(test_id);
                disable run_v3_case;
            end

            // Real multi-module tests are scoped to the DUT behavior required
            // by each case; none relies on the full convolution numerical Golden.
            if (idx == 10 || idx == 11 || idx == 17 || (idx >= 18 && idx <= 21) ||
                (idx >= 27 && idx <= 31) || (idx >= 36 && idx <= 38)) begin
                case (idx)
                    10: run_v3_stage_probe(8,8,1,5,1,1,1,0,1,5,0,0,
                                           300+idx,300+idx,0,test_id,1,0);
                    11: run_v3_stage_probe(13,8,2,4,1,1,1,0,2,4,0,0,
                                           300+idx,300+idx,0,test_id,1,0);
                    17: run_v3_stage_probe(8,8,2,2,3,3,1,1,2,2,0,0,
                                           300+idx,300+idx,0,test_id,1,0);
                    18,19,20: run_v3_stage_probe(3,8,2,2,1,1,1,0,2,2,1,0,
                                                300+idx,300+idx,0,test_id,1,0);
                    21: run_v3_stage_probe(3,8,2,2,1,1,1,0,2,2,0,0,
                                           300+idx,300+idx,0,test_id,1,0);
                    27: run_v3_stage_probe(16,8,2,4,1,1,1,0,2,4,0,1,
                                           300+idx,300+idx,0,test_id,1,0);
                    28: run_v3_stage_probe(512,8,1,1,1,1,1,0,1,1,0,1,
                                           300+idx,300+idx,0,test_id,1,0);
                    29: run_v3_stage_probe(16,8,4,8,1,1,1,0,2,4,0,1,
                                           300+idx,300+idx,0,test_id,1,0);
                    30: run_v3_stage_probe(520,8,1,1,1,1,1,0,1,1,0,1,
                                           300+idx,300+idx,0,test_id,1,0);
                    31: run_v3_stage_probe(8,5,2,4,1,1,1,0,2,4,0,0,
                                           300+idx,300+idx,0,test_id,1,0);
                    36: run_v3_stage_probe(8,8,4,8,1,1,1,0,2,4,0,0,
                                           300+idx,300+idx,0,test_id,1,0);
                    37: run_v3_stage_probe(8,16,4,8,1,1,1,0,2,4,0,0,
                                           300+idx,300+idx,7,test_id,1,0);
                    // V3.38 uses a targeted WREADY hold until the next P_TILE
                    // enters Postprocess. Do not combine it with mode-7's
                    // unrelated fixed-length W stall.
                    38: run_v3_stage_probe(16,16,4,8,1,1,1,0,2,4,0,0,
                                           300+idx,300+idx,0,test_id,1,0);
                    default: ;
                endcase

                if (idx == 17)
                    check1(e2e_last_input_r_beats < e2e_last_ibuf_writes,1'b1,
                           {test_id,".padding_generated_without_dsram_read"});
                if (idx == 27) begin
                    force dut.run_kernel_h = 8'd1; force dut.run_kernel_w = 8'd1;
                    force dut.load_c_base = 16'd16;
                    force dut.load_wbuf_resident_icb_base = 16'd0;
                    force dut.weight_ic_lane = 3'd3;
                    force dut.weight_kh = 8'd0; force dut.weight_kw = 8'd0;
                    #1;
                    check32(dut.load_wbuf_dst_row,32'd11,{test_id,".resident_slot_formula"});
                    // load_wbuf_dst_bank is an OC lane, NOT the Ping/Pong set.
                    // Real WBUF set coverage is captured by the E2E monitor.
                    check32({30'd0,e2e_last_wbuf_write_set_mask},32'd3,
                            {test_id,".resident_both_wbuf_sets_written"});
                    check32({30'd0,e2e_last_compute_set_mask},32'd3,
                            {test_id,".resident_both_compute_sets_launched"});
                    release dut.run_kernel_h; release dut.run_kernel_w;
                    release dut.load_c_base; release dut.load_wbuf_resident_icb_base;
                    release dut.weight_ic_lane; release dut.weight_kh; release dut.weight_kw;
                end
                if (idx == 28)
                    check1(dut.run_weight_residency_en,1'b1,{test_id,".exact_capacity_residency"});
                if (idx == 30)
                    check1(dut.run_weight_residency_en,1'b0,{test_id,".above_capacity_fallback"});
                if (idx == 31)
                    check32({24'd0,dut.oc_valid_mask},32'h0000_001F,{test_id,".oc_tail_mask"});
                if (idx == 36) begin
                    check32(e2e_last_tile_entries,32'd4,{test_id,".producer_switch_tile_count"});
                    check1(e2e_last_obuf_bank_switches > 0,1'b1,
                           {test_id,".producer_bank_switch_observed"});
                end
                if (idx == 37)
                    check1(e2e_last_distinct_store_contexts > 1,1'b1,
                           {test_id,".multiple_distinct_snapshot_contexts"});
                if (idx == 38) begin
                    check1(e2e_last_pp_store_overlap_count > 0,1'b1,
                           {test_id,".producer_consumer_overlap_observed"});
                    check32({30'd0,e2e_last_store_bank_mask},32'd3,
                            {test_id,".both_obuf_store_banks_actually_used"});
                    check32({30'd0,e2e_last_pp_bank_mask},32'd3,
                            {test_id,".both_obuf_producer_banks_actually_used"});
                end
                finish_test(test_id);
                disable run_v3_case;
            end

            if (idx <= 3) begin
                // Bias cases must traverse the real Read Worker; direct BBUF
                // deposit would not verify address, beat count or tail lanes.
                if (idx == 1)
                    check_bias_load_to_buffer(8'hFF,32'h0000_3000,32'h8100_0000,test_id);
                else if (idx == 2)
                    check_bias_load_to_buffer(8'h1F,32'h0000_3100,32'h8200_0000,test_id);
                else begin
                    force dut.run_bias_base = 32'h0000_3200;
                    force dut.u_npu_controller.current_oc_base = 16'd16;
                    #1;
                    check32(dut.bias_addr,32'h0000_3240,{test_id,".oc_base_address_offset"});
                    release dut.run_bias_base;
                    release dut.u_npu_controller.current_oc_base;
                    check_bias_load_to_buffer(8'hFF,32'h0000_3240,32'h8300_0000,test_id);
                end
            end
            else if (idx == 9) begin
                // Eight P lanes use independent bank addresses in the same
                // read cycle. A swapped bank or shared-address bug must fail.
                for (b=0; b<8; b=b+1) begin
                    force dut.ibuf_we = 1'b1;
                    force dut.ibuf_wbank = 1'b0;
                    force dut.load_ibuf_dst_bank = b[2:0];
                    force dut.ibuf_waddr = b[5:0];
                    force dut.ibuf_wdata = 32'hB900_0000 | (b*32'h101);
                    @(posedge clk); #1;
                    release dut.ibuf_we; release dut.ibuf_wbank;
                    release dut.load_ibuf_dst_bank; release dut.ibuf_waddr;
                    release dut.ibuf_wdata;
                end
                force dut.ibuf_rd_en = 1'b1;
                force dut.ibuf_rd_pp = 1'b0;
                force dut.ibuf_rd_addr[0] = 6'd0;

                force dut.ibuf_rd_addr[1] = 6'd1;
                force dut.ibuf_rd_addr[2] = 6'd2;
                force dut.ibuf_rd_addr[3] = 6'd3;
                force dut.ibuf_rd_addr[4] = 6'd4;
                force dut.ibuf_rd_addr[5] = 6'd5;
                force dut.ibuf_rd_addr[6] = 6'd6;
                force dut.ibuf_rd_addr[7] = 6'd7;

                @(posedge clk); #1;
                check1(dut.ibuf_rd_valid,1'b1,{test_id,".rd_valid"});
                for (b=0; b<8; b=b+1)
                    check32(dut.ibuf_rd_data[b],32'hB900_0000 | (b*32'h101),
                            $sformatf("%s.P%0d_bank_data",test_id,b));
                release dut.ibuf_rd_en; release dut.ibuf_rd_pp;
                
                release dut.ibuf_rd_addr[0];
                release dut.ibuf_rd_addr[1];
                release dut.ibuf_rd_addr[2];
                release dut.ibuf_rd_addr[3];
                release dut.ibuf_rd_addr[4];
                release dut.ibuf_rd_addr[5];
                release dut.ibuf_rd_addr[6];
                release dut.ibuf_rd_addr[7];

            end
            else if (idx >= 12 && idx <= 16) begin
                // Padding geometry is checked on both sides of the boundary:
                // the selected padding coordinate must be out-of-bounds, while
                // the adjacent real coordinate must map to the exact input byte.
                force dut.run_input_base = 32'h0000_1000;
                force dut.run_input_h = 16'd4;
                force dut.run_input_w = 16'd4;
                force dut.run_input_c = 16'd8;
                force dut.load_c_base = 16'd0;
                force dut.run_input_rgb888_en = 1'b0;

                if (idx == 12) begin
                    force dut.u_npu_addr_gen.input_union_origin_h = -32'sd1;
                    force dut.u_npu_addr_gen.input_union_origin_w = 32'sd0;
                    force dut.input_union_row = 16'd0; force dut.input_union_col = 16'd0;
                    #1; check1(dut.input_in_bounds,1'b0,{test_id,".top_padding"});
                    force dut.input_union_row = 16'd1;
                    #1; check1(dut.input_in_bounds,1'b1,{test_id,".adjacent_real"});
                    check32(dut.input_native_addr,32'h0000_1000,{test_id,".adjacent_address"});
                end else if (idx == 13) begin
                    force dut.u_npu_addr_gen.input_union_origin_h = 32'sd3;
                    force dut.u_npu_addr_gen.input_union_origin_w = 32'sd0;
                    force dut.input_union_row = 16'd0; force dut.input_union_col = 16'd0;
                    #1; check1(dut.input_in_bounds,1'b1,{test_id,".last_real_row"});
                    check32(dut.input_native_addr,32'h0000_1060,{test_id,".last_real_address"});
                    force dut.input_union_row = 16'd1;
                    #1; check1(dut.input_in_bounds,1'b0,{test_id,".bottom_padding"});
                end else if (idx == 14) begin
                    force dut.u_npu_addr_gen.input_union_origin_h = 32'sd0;
                    force dut.u_npu_addr_gen.input_union_origin_w = -32'sd1;
                    force dut.input_union_row = 16'd0; force dut.input_union_col = 16'd0;
                    #1; check1(dut.input_in_bounds,1'b0,{test_id,".left_padding"});
                    force dut.input_union_col = 16'd1;
                    #1; check1(dut.input_in_bounds,1'b1,{test_id,".adjacent_real"});
                    check32(dut.input_native_addr,32'h0000_1000,{test_id,".adjacent_address"});
                end else if (idx == 15) begin
                    force dut.u_npu_addr_gen.input_union_origin_h = 32'sd0;
                    force dut.u_npu_addr_gen.input_union_origin_w = 32'sd3;
                    force dut.input_union_row = 16'd0; force dut.input_union_col = 16'd0;
                    #1; check1(dut.input_in_bounds,1'b1,{test_id,".last_real_col"});
                    check32(dut.input_native_addr,32'h0000_1018,{test_id,".last_real_address"});
                    force dut.input_union_col = 16'd1;
                    #1; check1(dut.input_in_bounds,1'b0,{test_id,".right_padding"});
                end else begin
                    force dut.u_npu_addr_gen.input_union_origin_h = -32'sd1;
                    force dut.u_npu_addr_gen.input_union_origin_w = -32'sd1;
                    force dut.input_union_row = 16'd0; force dut.input_union_col = 16'd0;
                    #1; check1(dut.input_in_bounds,1'b0,{test_id,".corner_padding"});
                    force dut.input_union_row = 16'd1; force dut.input_union_col = 16'd1;
                    #1; check1(dut.input_in_bounds,1'b1,{test_id,".diagonal_real"});
                    check32(dut.input_native_addr,32'h0000_1000,{test_id,".diagonal_address"});
                end

                release dut.run_input_base; release dut.run_input_h; release dut.run_input_w;
                release dut.run_input_c; release dut.load_c_base; release dut.run_input_rgb888_en;
                release dut.u_npu_addr_gen.input_union_origin_h; release dut.u_npu_addr_gen.input_union_origin_w;
                release dut.input_union_row; release dut.input_union_col;
            end
            else if (idx == 25) begin : v3_25_real_ping_pong
                // V3.25: Verify *automatic* WBUF ping/pong alternation across
                // two C_BLOCKs. No force is permitted on the WBUF path.
                // Cin=16 -> CB0 (IC0..7, Ping) and CB1 (IC8..15, Pong).
                // K3x3 -> each CB writes 8*3*3=72 8-lane WBUF rows.
                integer seen_writes;
                integer seen_compute_launches;
                integer seen_wbuf_reads[0:1];
                integer seen_writes_per_set[0:1];
                integer expected_cb;
                integer expected_row;
                integer expected_ic;
                integer expected_kh;
                integer expected_kw;
                integer lane_i;
                logic [71:0] row_seen[0:1];
                logic [7:0] expected_weight;
                logic active_compute_set;
                bit compute_started;
                bit job_done_seen;

                seen_writes = 0;
                seen_compute_launches = 0;
                seen_writes_per_set[0] = 0;
                seen_writes_per_set[1] = 0;
                seen_wbuf_reads[0] = 0;
                seen_wbuf_reads[1] = 0;
                row_seen[0] = '0;
                row_seen[1] = '0;
                active_compute_set = 1'b0;
                compute_started = 1'b0;
                job_done_seen = 1'b0;
                seed_local = 325;

                fork
                    begin : run_real_job
                        run_v3_stage_probe(
                            16,8,       // Cin, Cout: 2 C_BLOCKs, 1 OC block
                            1,1,        // OH, OW: 1 output pixel
                            3,3,        // KH, KW: 3x3 kernel
                            1,0,        // Stride=1, Padding=0
                            1,1,        // P_TILE=1x1
                            0,0,        // Native input, streaming weights
                            seed_local,seed_local,0,
                            test_id,1,0
                        );
                    end
                    begin : observe_real_wbuf
                        // Sampling on negedge matches the E2E monitor and
                        // avoids races with posedge/NBA DUT updates.
                        while (!job_done_seen) begin
                            @(negedge clk);

                            if (dut.wbuf_we) begin
                                // Derive expected CB from transaction order,
                                // *not* from the DUT's load_bank signal.
                                expected_cb = seen_writes / 72;
                                expected_row = seen_writes % 72;

                                if (expected_cb < 2) begin
                                    check1(dut.wbuf_wbank,expected_cb[0],
                                        $sformatf("%s.CB%0d_write_set",test_id,expected_cb));
                                    check32({24'd0,dut.wbuf_waddr},expected_row,
                                        $sformatf("%s.CB%0d_write_row%0d",test_id,
                                                  expected_cb,expected_row));
                                    check32({24'd0,dut.wbuf_bank_we},32'hFF,
                                        $sformatf("%s.CB%0d_all_OC_lanes_enabled",test_id,
                                                  expected_cb));

                                    if (dut.wbuf_waddr < 72) begin
                                        check1(row_seen[expected_cb][dut.wbuf_waddr],1'b0,
                                            $sformatf("%s.CB%0d_row%0d_not_duplicate",test_id,
                                                      expected_cb,dut.wbuf_waddr));
                                        row_seen[expected_cb][dut.wbuf_waddr] = 1'b1;
                                    end
                                    seen_writes_per_set[expected_cb]++;

                                    // Physical WBUF row layout: [IC lane][KH][KW].
                                    // Compare all eight OC lanes with a TB-only
                                    // pattern computed from absolute input IC.
                                    expected_ic = expected_cb*8 + expected_row/9;
                                    expected_kh = (expected_row%9)/3;
                                    expected_kw = expected_row%3;
                                    for (lane_i=0; lane_i<8; lane_i++) begin
                                        expected_weight = tb_weight_pattern(
                                            expected_ic,expected_kh,expected_kw,
                                            lane_i,seed_local);
                                        check32({24'd0,dut.wbuf_wdata[lane_i]},
                                                {24'd0,expected_weight},
                                            $sformatf("%s.CB%0d_row%0d_OC%0d_data",test_id,
                                                      expected_cb,expected_row,lane_i));
                                    end
                                end else begin
                                    check1(1'b0,1'b1,{test_id,".extra_wbuf_write"});
                                end
                                seen_writes++;
                            end

                            if (dut.compute_start) begin
                                if (seen_compute_launches < 2) begin
                                    check32({16'd0,dut.compute_c_base},
                                            seen_compute_launches*8,
                                        $sformatf("%s.compute%0d_ic_base",test_id,
                                                  seen_compute_launches));
                                    check1(dut.compute_bank,seen_compute_launches[0],
                                        $sformatf("%s.compute%0d_set",test_id,
                                                  seen_compute_launches));
                                    active_compute_set = seen_compute_launches[0];
                                    compute_started = 1'b1;
                                end else begin
                                    check1(1'b0,1'b1,{test_id,".extra_compute_launch"});
                                end
                                seen_compute_launches++;
                            end

                            if (dut.wbuf_rd_en) begin
                                check1(compute_started,1'b1,
                                       {test_id,".wbuf_read_requires_compute_launch"});
                                if (compute_started) begin
                                    check1(dut.wbuf_rd_pp,active_compute_set,
                                        {test_id,".wbuf_read_uses_active_compute_set"});
                                    seen_wbuf_reads[active_compute_set]++;
                                end
                            end

                            if (dut.npu_done)
                                job_done_seen = 1'b1;
                        end
                    end
                join

                // Exact count and row coverage; a PASS requires that both
                // physical sets were actually written AND read by Compute.
                check32(seen_writes,32'd144,{test_id,".exact_144_wbuf_writes"});
                check32(seen_writes_per_set[0],32'd72,
                        {test_id,".ping_72_wbuf_rows"});
                check32(seen_writes_per_set[1],32'd72,
                        {test_id,".pong_72_wbuf_rows"});
                check32(seen_compute_launches,32'd2,
                        {test_id,".exact_two_compute_launches"});
                check1(row_seen[0] == {72{1'b1}},1'b1,
                       {test_id,".ping_all_rows_covered"});
                check1(row_seen[1] == {72{1'b1}},1'b1,
                       {test_id,".pong_all_rows_covered"});
                check1(seen_wbuf_reads[0] > 0,1'b1,
                       {test_id,".compute_reads_ping"});
                check1(seen_wbuf_reads[1] > 0,1'b1,
                       {test_id,".compute_reads_pong"});
                finish_test(test_id);
            end
            else if ((idx == 23) || (idx == 24) || (idx == 26)) begin
                // WBUF: write all eight OC banks at a common row and read
                // them synchronously. This covers bank identity and parity.
                force dut.wbuf_we = 1'b1;
                force dut.wbuf_wbank = (idx[0]);
                force dut.wbuf_waddr = 8'd17;
                force dut.wbuf_bank_we = 8'hFF;
                force dut.wbuf_wdata[0] = 8'h11;
                force dut.wbuf_wdata[1] = 8'h22;
                force dut.wbuf_wdata[2] = 8'h33;
                force dut.wbuf_wdata[3] = 8'h44;
                force dut.wbuf_wdata[4] = 8'h55;
                force dut.wbuf_wdata[5] = 8'h66;
                force dut.wbuf_wdata[6] = 8'h77;
                force dut.wbuf_wdata[7] = 8'h7F;
                @(posedge clk); #1;
                release dut.wbuf_we; release dut.wbuf_wbank;
                release dut.wbuf_waddr; release dut.wbuf_bank_we;
                release dut.wbuf_wdata[0]; release dut.wbuf_wdata[1];
                release dut.wbuf_wdata[2]; release dut.wbuf_wdata[3];
                release dut.wbuf_wdata[4]; release dut.wbuf_wdata[5];
                release dut.wbuf_wdata[6]; release dut.wbuf_wdata[7];
                force dut.wbuf_rd_en = 1'b1;
                force dut.wbuf_rd_pp = idx[0];
                force dut.wbuf_rd_addr = 8'd17;
                @(posedge clk); #1;
                check1(dut.wbuf_rd_valid, 1'b1, {test_id, ".rd_valid"});
                check32({24'd0,dut.wbuf_rd_data[0]}, 32'h11, {test_id, ".oc0"});
                check32({24'd0,dut.wbuf_rd_data[1]}, 32'h22, {test_id, ".oc1"});
                check32({24'd0,dut.wbuf_rd_data[2]}, 32'h33, {test_id, ".oc2"});
                check32({24'd0,dut.wbuf_rd_data[3]}, 32'h44, {test_id, ".oc3"});
                check32({24'd0,dut.wbuf_rd_data[4]}, 32'h55, {test_id, ".oc4"});
                check32({24'd0,dut.wbuf_rd_data[5]}, 32'h66, {test_id, ".oc5"});
                check32({24'd0,dut.wbuf_rd_data[6]}, 32'h77, {test_id, ".oc6"});
                check32({24'd0,dut.wbuf_rd_data[7]}, 32'h7F, {test_id, ".oc7"});
                release dut.wbuf_rd_en; release dut.wbuf_rd_pp; release dut.wbuf_rd_addr;

                if (idx == 23 || idx == 24) begin
                    force dut.run_kernel_h = 8'd3;
                    force dut.run_kernel_w = 8'd3;
                    force dut.load_wbuf_resident_icb_base = 16'd0;
                    force dut.load_c_base = 16'd0;
                    force dut.weight_ic_lane = (idx == 24) ? 3'd5 : 3'd0;
                    force dut.weight_kh = (idx == 23) ? 8'd2 : 8'd0;
                    force dut.weight_kw = (idx == 23) ? 8'd1 : 8'd0;
                    #1;
                    if (idx == 23)
                        check32(dut.load_wbuf_dst_row,32'd7,{test_id,".kh_kw_row_mapping"});
                    if (idx == 24) begin
                        // Exhaustive AddrGen mapping at the module boundary:
                        // all 8 IC lanes and all 3x3 kernel coordinates.
                        // TB drives only AddrGen INPUTS, never its row output.
                        for (ic_i=0; ic_i<8; ic_i=ic_i+1)
                            for (kh_i=0; kh_i<3; kh_i=kh_i+1)
                                for (kw_i=0; kw_i<3; kw_i=kw_i+1) begin
                                    force dut.weight_ic_lane = ic_i[2:0];
                                    force dut.weight_kh = kh_i[7:0];
                                    force dut.weight_kw = kw_i[7:0];
                                    #1;
                                    check1(dut.load_wbuf_dst_valid,1'b1,
                                           $sformatf("%s.ic%0d.kh%0d.kw%0d.valid",
                                                     test_id,ic_i,kh_i,kw_i));
                                    check32({24'd0,dut.load_wbuf_dst_row},
                                            ic_i*9+kh_i*3+kw_i,
                                            $sformatf("%s.ic%0d.kh%0d.kw%0d.row",
                                                      test_id,ic_i,kh_i,kw_i));
                                end
                    end
                    release dut.run_kernel_h; release dut.run_kernel_w;
                    release dut.load_wbuf_resident_icb_base; release dut.load_c_base;
                    release dut.weight_ic_lane; release dut.weight_kh; release dut.weight_kw;
                end
                if (idx == 26) begin
                    force dut.run_kernel_h = 8'd3;
                    force dut.run_kernel_w = 8'd3;
                    force dut.load_c_base = 16'd16;
                    force dut.load_wbuf_resident_icb_base = 16'd2;
                    force dut.weight_ic_lane = 3'd2;
                    force dut.weight_kh = 8'd1;
                    force dut.weight_kw = 8'd2;
                    #1;
                    check32(dut.load_wbuf_dst_row, 32'd23, {test_id, ".streaming_slot0"});
                    // Independent slot/ICB mapping: each PAIR of C_BLOCKs
                    // shares a slot; each slot consumes 8*KH*KW WBUF rows.
                    // No Load, Compute, Requant or Store execution required.
                    force dut.load_wbuf_resident_icb_base = 16'd0;
                    for (cb_i=0; cb_i<4; cb_i=cb_i+1) begin
                        force dut.load_c_base = (cb_i*8);
                        #1;
                        check1(dut.load_wbuf_dst_valid,1'b1,
                               $sformatf("%s.cb%0d.valid",test_id,cb_i));
                        check32({24'd0,dut.load_wbuf_dst_row},
                                (cb_i/2)*72+23,
                                $sformatf("%s.cb%0d.slot_row",test_id,cb_i));
                    end
                    release dut.run_kernel_h; release dut.run_kernel_w;
                    release dut.load_c_base; release dut.load_wbuf_resident_icb_base;
                    release dut.weight_ic_lane; release dut.weight_kh; release dut.weight_kw;
                end

            end
            else begin
                // OBUF cases keep the existing real producer/consumer ports,
                // but vary address/data to match each registry requirement.
                if (idx == 34) begin
                    for (b=0; b<32; b=b+1) begin
                        force dut.obuf_we = 1'b1;
                        force dut.obuf_wbank = 1'b0;
                        force dut.obuf_waddr = b[4:0];
                        force dut.obuf_wdata = 64'hA500_0000_0000_0000 | b;
                        @(posedge clk); #1;
                        release dut.obuf_we; release dut.obuf_wbank;
                        release dut.obuf_waddr; release dut.obuf_wdata;
                    end
                    for (b=0; b<32; b=b+1) begin
                        force dut.obuf_re = 1'b1;
                        force dut.obuf_rbank = 1'b0;
                        force dut.obuf_raddr = b[15:0];
                        @(posedge clk); #1;
                        check1(dut.obuf_rvalid,1'b1,$sformatf("%s.P%0d_valid",test_id,b));
                        check32(dut.obuf_rdata[31:0],b,$sformatf("%s.P%0d_low",test_id,b));
                        check32(dut.obuf_rdata[63:32],32'hA500_0000,
                                $sformatf("%s.P%0d_high",test_id,b));
                    end
                    release dut.obuf_re; release dut.obuf_rbank; release dut.obuf_raddr;
                end else begin
                    force dut.obuf_we = 1'b1;
                    force dut.obuf_wbank = 1'b0;
                    force dut.obuf_waddr = 5'd7;
                    force dut.obuf_wdata = 64'h8877_6655_4433_2211;
                    @(posedge clk); #1;
                    release dut.obuf_we; release dut.obuf_wbank;
                    release dut.obuf_waddr; release dut.obuf_wdata;

                    force dut.obuf_re = 1'b1;
                    force dut.obuf_rbank = 1'b0;
                    force dut.obuf_raddr = 16'd7;
                    if (idx == 35) begin
                        #1;
                        check1(dut.obuf_rvalid,1'b0,{test_id,".not_valid_same_cycle"});
                    end
                    @(posedge clk); #1;
                    check1(dut.obuf_rvalid,1'b1,{test_id,".read_valid_next_cycle"});
                    check32(dut.obuf_rdata[31:0],32'h4433_2211,{test_id,".low32"});
                    check32(dut.obuf_rdata[63:32],32'h8877_6655,{test_id,".high32"});
                    if (idx == 33) begin
                        check32({24'd0,dut.obuf_rdata[7:0]},32'h11,{test_id,".OC0_byte0"});
                        check32({24'd0,dut.obuf_rdata[15:8]},32'h22,{test_id,".OC1_byte1"});
                        check32({24'd0,dut.obuf_rdata[23:16]},32'h33,{test_id,".OC2_byte2"});
                        check32({24'd0,dut.obuf_rdata[31:24]},32'h44,{test_id,".OC3_byte3"});
                        check32({24'd0,dut.obuf_rdata[39:32]},32'h55,{test_id,".OC4_byte4"});
                        check32({24'd0,dut.obuf_rdata[47:40]},32'h66,{test_id,".OC5_byte5"});
                        check32({24'd0,dut.obuf_rdata[55:48]},32'h77,{test_id,".OC6_byte6"});
                        check32({24'd0,dut.obuf_rdata[63:56]},32'h88,{test_id,".OC7_byte7"});
                    end
                    release dut.obuf_re; release dut.obuf_rbank; release dut.obuf_raddr;
                end
            end

            finish_test(test_id);
        end
    endtask

    // ------------------------------------------------------------
    // V4: 8x8 PE Array / PSUM / C3 commit
    // ------------------------------------------------------------
    task run_v3_1_bias_load_8_oc;
        run_v3_case(1, "V3.1");
    endtask

    task run_v3_2_bias_oc_tail;
        run_v3_case(2, "V3.2");
    endtask

    task run_v3_3_bias_base_offset;
        run_v3_case(3, "V3.3");
    endtask

    task run_v3_4_ibuf_single_entry;
        run_v3_case(4, "V3.4");
    endtask

    task run_v3_5_low_high_half_ordering;
        run_v3_case(5, "V3.5");
    endtask

    task run_v3_6_ibuf_8_bank_basic_mapping;
        run_v3_case(6, "V3.6");
    endtask

    task run_v3_7_row_base_metadata;
        run_v3_case(7, "V3.7");
    endtask

    task run_v3_8_multi_row_input_union;
        run_v3_case(8, "V3.8");
    endtask

    task run_v3_9_multi_bank_compute_read;
        run_v3_case(9, "V3.9");
    endtask

    task run_v3_10_p_tail_read;
        run_v3_case(10, "V3.10");
    endtask

    task run_v3_11_ic_tail_input;
        run_v3_case(11, "V3.11");
    endtask

    task run_v3_12_padding_top;
        run_v3_case(12, "V3.12");
    endtask

    task run_v3_13_padding_bottom;
        run_v3_case(13, "V3.13");
    endtask

    task run_v3_14_padding_left;
        run_v3_case(14, "V3.14");
    endtask

    task run_v3_15_padding_right;
        run_v3_case(15, "V3.15");
    endtask

    task run_v3_16_padding_corner;
        run_v3_case(16, "V3.16");
    endtask

    task run_v3_17_padding_no_dsram_access;
        run_v3_case(17, "V3.17");
    endtask

    task run_v3_18_rgb888_basic;
        run_v3_case(18, "V3.18");
    endtask

    task run_v3_19_rgb_high_lanes_zero;
        run_v3_case(19, "V3.19");
    endtask

    task run_v3_20_rgb_two_half_write;
        run_v3_case(20, "V3.20");
    endtask

    task run_v3_21_cin_eq_3_native_mode;
        run_v3_case(21, "V3.21");
    endtask

    task run_v3_22_wbuf_8_oc_banks;
        run_v3_case(22, "V3.22");
    endtask

    task run_v3_23_kernel_row_col_mapping;
        run_v3_case(23, "V3.23");
    endtask

    task run_v3_24_ic_lane_mapping;
        run_v3_case(24, "V3.24");
    endtask

    task run_v3_25_ping_pong_alternation;
        run_v3_case(25, "V3.25");
    endtask

    task run_v3_26_streaming_slot;
        run_v3_case(26, "V3.26");
    endtask

    task run_v3_27_residency_slot_mapping;
        run_v3_case(27, "V3.27");
    endtask

    task run_v3_28_residency_exact_capacity;
        run_v3_case(28, "V3.28");
    endtask

    task run_v3_29_residency_below_capacity;
        run_v3_case(29, "V3.29");
    endtask

    task run_v3_30_residency_above_capacity;
        run_v3_case(30, "V3.30");
    endtask

    task run_v3_31_oc_tail_weight_bank;
        run_v3_case(31, "V3.31");
    endtask

    task run_v3_32_obuf_single_write;
        run_v3_case(32, "V3.32");
    endtask

    task run_v3_33_byte_lane_ordering;
        run_v3_case(33, "V3.33");
    endtask

    task run_v3_34_obuf_32_entries;
        run_v3_case(34, "V3.34");
    endtask

    task run_v3_35_obuf_sync_read;
        run_v3_case(35, "V3.35");
    endtask

    task run_v3_36_ping_pong_producer_switch;
        run_v3_case(36, "V3.36");
    endtask

    task run_v3_37_bank_context_snapshot;
        run_v3_case(37, "V3.37");
    endtask

    task run_v3_38_producer_consumer_isolation;
        run_v3_case(38, "V3.38");
    endtask


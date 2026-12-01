// V4 Compute datapath / PE / PSUM testcases
    task run_v4_case(input integer idx, input string test_id);
        integer p;
        integer oc;
        integer rep;
        integer in_v;
        integer wt_v;
        integer batch_v;
        integer expected_v;
        integer cin_v;
        integer pcount_v;
        integer batches_v;
        integer remaining_v;
        logic [7:0] p_mask;
        logic [7:0] oc_mask;
        begin
            $display("[TEST][%s] Compute Datapath", test_id);
            tb_reset_clean();

            // Second-round strengthening for cases whose intent requires
            // genuine C_BLOCK boundaries or direct C0/C1 pipeline observation.
            if (idx == 16 || (idx >= 17 && idx <= 20) || idx == 36 ||
                idx == 37 || idx == 40 || idx == 41) begin
                if (idx == 16) begin
                    // Physical clear: seed all four PSUM batches, clear once,
                    // then read every batch back as zero.
                    force dut.c2_valid = 1'b1;
                    force dut.c2_p_valid_mask = 8'hFF;
                    force dut.c2_ic_valid = 1'b1;
                    force dut.c2_oc_valid_mask = 8'hFF;
                    force dut.c2_last = 1'b0;
                    force dut.c2_input[0] = 8'sd7; force dut.c2_input[1] = 8'sd7;
                    force dut.c2_input[2] = 8'sd7; force dut.c2_input[3] = 8'sd7;
                    force dut.c2_input[4] = 8'sd7; force dut.c2_input[5] = 8'sd7;
                    force dut.c2_input[6] = 8'sd7; force dut.c2_input[7] = 8'sd7;
                    force dut.c2_weight[0] = 8'sd9; force dut.c2_weight[1] = 8'sd9;
                    force dut.c2_weight[2] = 8'sd9; force dut.c2_weight[3] = 8'sd9;
                    force dut.c2_weight[4] = 8'sd9; force dut.c2_weight[5] = 8'sd9;
                    force dut.c2_weight[6] = 8'sd9; force dut.c2_weight[7] = 8'sd9;
                    for (batch_v=0; batch_v<4; batch_v=batch_v+1) begin
                        force dut.c2_p_batch_idx = batch_v[1:0];
                        @(posedge clk); #1;
                    end
                    force dut.psum_clear_start = 1'b1;
                    @(posedge clk); #1;
                    force dut.psum_clear_start = 1'b0;
                    force dut.c2_valid = 1'b0;
                    for (batch_v=0; batch_v<4; batch_v=batch_v+1) begin
                        force dut.post_p_batch_idx = batch_v[1:0]; #1;
                        for (p=0; p<8; p=p+1)
                            for (oc=0; oc<8; oc=oc+1)
                                check32(dut.u_pe_array.pe_psum[p][oc],32'd0,
                                        $sformatf("%s.batch%0d.PE[%0d][%0d]_cleared",
                                                  test_id,batch_v,p,oc));
                    end
                    release dut.c2_valid; release dut.c2_p_valid_mask;
                    release dut.c2_ic_valid; release dut.c2_oc_valid_mask;
                    release dut.c2_last; release dut.c2_p_batch_idx;
                    release dut.post_p_batch_idx; release dut.psum_clear_start;
                    release dut.c2_input[0]; release dut.c2_input[1];
                    release dut.c2_input[2]; release dut.c2_input[3];
                    release dut.c2_input[4]; release dut.c2_input[5];
                    release dut.c2_input[6]; release dut.c2_input[7];
                    release dut.c2_weight[0]; release dut.c2_weight[1];
                    release dut.c2_weight[2]; release dut.c2_weight[3];
                    release dut.c2_weight[4]; release dut.c2_weight[5];
                    release dut.c2_weight[6]; release dut.c2_weight[7];

                    // Lifecycle clear: two real C_BLOCKs of all-one data must
                    // accumulate to 16. A mistaken clear at the CB boundary
                    // leaves 8 and is directly observable here.
                    run_npu_compute_probe(16,8,1,1,1,1,1,0,1,1,0,0,
                                      9016,9016,0,test_id,1,0);
                    check32(e2e_last_compute_launches,32'd2,{test_id,".two_real_cblocks"});
                    check32(e2e_last_post_psum00,32'd16,{test_id,".no_clear_at_cblock_boundary"});
                end else if (idx >= 17 && idx <= 20) begin
                    if (idx == 17) cin_v = 8;
                    else if (idx == 18) cin_v = 16;
                    else if (idx == 19) cin_v = 24;
                    else cin_v = 256;
                    run_npu_compute_probe(cin_v,8,1,1,1,1,1,0,1,1,0,0,
                                      9000+idx,9000+idx,0,test_id,1,0);
                    check32(e2e_last_compute_launches,(cin_v+7)/8,
                            {test_id,".exact_real_cblock_count"});
                    check32(e2e_last_post_psum00,cin_v,
                            {test_id,".final_psum_across_real_cblocks"});
                end else if (idx == 36 || idx == 37) begin
                    run_npu_compute_probe(8,8,1,8,1,1,1,0,1,8,0,0,
                                      9000+idx,9000+idx,0,test_id,1,0);
                    // Single launch: exact token counts plus the common
                    // C0->C1->C2->C3 Last/context checks. Merely observing
                    // one request cannot prove that early Last was harmless.
                    check32(e2e_last_c0_valid_cycles,32'd8,{test_id,".C0_eight_tokens"});
                    check32(e2e_last_c1_valid_cycles,32'd8,{test_id,".C1_eight_tokens"});
                    check32(e2e_last_c2_valid_cycles,32'd8,{test_id,".C2_eight_tokens"});
                    check32(e2e_last_c3_valid_cycles,32'd8,{test_id,".C3_eight_commits"});
                end else if (idx == 40) begin
                    run_npu_compute_probe(8,8,1,8,1,1,1,0,1,8,0,0,
                                      9040,9040,0,test_id,1,0);
                    // A single 8-token launch is required to be continuous.
                    // The shared Monitor checks every C0->C1->C2->C3 edge,
                    // context/last alignment and all C2 operand bytes
                    // against the IC/P/OC-distinct seed-9040 pattern.
                    check32(e2e_last_c0_valid_cycles,32'd8,{test_id,".C0_exact_8"});
                    check32(e2e_last_c1_valid_cycles,32'd8,{test_id,".C1_exact_8"});
                    check32(e2e_last_c2_valid_cycles,32'd8,{test_id,".C2_exact_8"});
                    check32(e2e_last_c3_valid_cycles,32'd8,{test_id,".C3_exact_8"});
                    check32(e2e_last_c0_max_run,32'd8,{test_id,".C0_full_run"});
                    check32(e2e_last_c1_max_run,32'd8,{test_id,".C1_full_run"});
                    check32(e2e_last_c2_max_run,32'd8,{test_id,".C2_full_run"});
                    check32(e2e_last_c3_max_run,32'd8,{test_id,".C3_full_run"});
                end else begin
                    run_npu_compute_probe(13,5,1,5,1,1,1,0,1,5,0,0,
                                      9041,9041,0,test_id,1,0);
                    force dut.post_p_batch_idx = 2'd0; #1;
                    for (p=0; p<8; p=p+1)
                        for (oc=0; oc<8; oc=oc+1) begin
                            if ((p >= 5) || (oc >= 5))
                                check32(dut.u_pe_array.pe_psum[p][oc],32'd0,
                                        $sformatf("%s.tail_invalid.PE[%0d][%0d]",test_id,p,oc));
                            else
                                check32(dut.u_pe_array.pe_psum[p][oc],32'd13,
                                        $sformatf("%s.tail_valid.PE[%0d][%0d]",test_id,p,oc));
                        end
                    release dut.post_p_batch_idx;

                    // V4.41 also proves that an invalid IC beat cannot modify
                    // an already accumulated valid/tail PSUM image.
                    force dut.c2_ic_valid = 1'b0;
                    force dut.c2_valid = 1'b1;
                    force dut.c2_p_valid_mask = 8'hFF;
                    force dut.c2_oc_valid_mask = 8'hFF;
                    @(posedge clk); #1;
                    force dut.c2_valid = 1'b0;
                    force dut.post_p_batch_idx = 2'd0; #1;
                    for (p=0; p<8; p=p+1)
                        for (oc=0; oc<8; oc=oc+1)
                            check32(dut.u_pe_array.pe_psum[p][oc],
                                    (p<5 && oc<5) ? 32'd13 : 32'd0,
                                    $sformatf("%s.tail_guard.PE[%0d][%0d]",test_id,p,oc));
                    release dut.post_p_batch_idx;
                    release dut.c2_ic_valid; release dut.c2_valid;
                    release dut.c2_p_valid_mask; release dut.c2_oc_valid_mask;
                end
                finish_test(test_id);
                disable run_v4_case;
            end

            // V4.38-V4.39 retain the existing real-pipeline E2E checks.
            if (idx == 38 || idx == 39) begin
                run_npu_compute_probe(8,8,1,1,1,1,1,0,1,1,0,0,
                                  436+idx,436+idx,0,test_id,0,0);
                finish_test(test_id);
                disable run_v4_case;
            end

            in_v = 3;
            wt_v = 5;
            batch_v = 0;
            p_mask = 8'hFF;
            oc_mask = 8'hFF;
            pcount_v = 8;

            case (idx)
                1: begin in_v=3; wt_v=5; end
                2: begin in_v=3; wt_v=-5; end
                3: begin in_v=-3; wt_v=5; end
                4: begin in_v=-3; wt_v=-5; end
                5: begin in_v=-128; wt_v=-128; end
                6: begin in_v=-128; wt_v=127; end
                7: begin in_v=127; wt_v=127; end
                8: begin in_v=0; wt_v=127; end
                9: begin in_v=127; wt_v=0; end
                10: begin p_mask=8'h01; oc_mask=8'h01; end
                11: begin p_mask=8'hFF; oc_mask=8'h01; end
                12: begin p_mask=8'h01; oc_mask=8'hFF; end
                16: begin in_v=7; wt_v=9; end
                17,18,19,20: begin in_v=2; wt_v=3; end
                21: begin in_v=-7; wt_v=3; end
                22: begin in_v=7; wt_v=3; end
                24: begin in_v=1; wt_v=127; end
                25: begin in_v=-1; wt_v=127; end
                26: pcount_v=1;
                27: pcount_v=7;
                28: pcount_v=8;
                29: pcount_v=9;
                30: pcount_v=15;
                31: pcount_v=16;
                32: pcount_v=17;
                33: pcount_v=24;
                34: pcount_v=31;
                35: pcount_v=32;
                default: ;
            endcase

            // Every V4 datapath case starts from a known PSUM image.
            force dut.psum_clear_start = 1'b1;
            @(posedge clk); #1;
            force dut.psum_clear_start = 1'b0;

            // V4.16 specifically proves all four PSUM batches are cleared,
            // not merely whichever batch happens to be selected afterwards.
            if (idx == 16) begin
                force dut.c2_valid = 1'b1;
                force dut.c2_p_valid_mask = 8'hFF;
                force dut.c2_ic_valid = 1'b1;
                force dut.c2_oc_valid_mask = 8'hFF;
                force dut.c2_last = 1'b0;
                force dut.c2_input[0] = 8'sd7; force dut.c2_input[1] = 8'sd7;
                force dut.c2_input[2] = 8'sd7; force dut.c2_input[3] = 8'sd7;
                force dut.c2_input[4] = 8'sd7; force dut.c2_input[5] = 8'sd7;
                force dut.c2_input[6] = 8'sd7; force dut.c2_input[7] = 8'sd7;
                force dut.c2_weight[0] = 8'sd9; force dut.c2_weight[1] = 8'sd9;
                force dut.c2_weight[2] = 8'sd9; force dut.c2_weight[3] = 8'sd9;
                force dut.c2_weight[4] = 8'sd9; force dut.c2_weight[5] = 8'sd9;
                force dut.c2_weight[6] = 8'sd9; force dut.c2_weight[7] = 8'sd9;

                for (batch_v=0; batch_v<4; batch_v=batch_v+1) begin
                    force dut.c2_p_batch_idx = batch_v[1:0];
                    @(posedge clk); #1;
                end

                force dut.psum_clear_start = 1'b1;
                @(posedge clk); #1;
                force dut.psum_clear_start = 1'b0;
                force dut.c2_valid = 1'b0;

                for (batch_v=0; batch_v<4; batch_v=batch_v+1) begin
                    force dut.post_p_batch_idx = batch_v[1:0];
                    #1;
                    for (p=0; p<8; p=p+1)
                        for (oc=0; oc<8; oc=oc+1)
                            check32(dut.u_pe_array.pe_psum[p][oc], 32'd0,
                                    $sformatf("%s.batch%0d.PE[%0d][%0d]_cleared",
                                              test_id,batch_v,p,oc));
                end
            end
            // V4.26-V4.35: genuinely exercise the 4 PSUM batches and tail masks.
            else if (idx >= 26 && idx <= 35) begin
                force dut.c2_valid = 1'b1;
                force dut.c2_ic_valid = 1'b1;
                force dut.c2_oc_valid_mask = 8'hFF;
                force dut.c2_last = 1'b0;
                force dut.c2_input[0] = 8'sd2; force dut.c2_input[1] = 8'sd2;
                force dut.c2_input[2] = 8'sd2; force dut.c2_input[3] = 8'sd2;
                force dut.c2_input[4] = 8'sd2; force dut.c2_input[5] = 8'sd2;
                force dut.c2_input[6] = 8'sd2; force dut.c2_input[7] = 8'sd2;
                force dut.c2_weight[0] = 8'sd3; force dut.c2_weight[1] = 8'sd3;
                force dut.c2_weight[2] = 8'sd3; force dut.c2_weight[3] = 8'sd3;
                force dut.c2_weight[4] = 8'sd3; force dut.c2_weight[5] = 8'sd3;
                force dut.c2_weight[6] = 8'sd3; force dut.c2_weight[7] = 8'sd3;

                batches_v = (pcount_v + 7) / 8;
                for (batch_v=0; batch_v<batches_v; batch_v=batch_v+1) begin
                    remaining_v = pcount_v - batch_v*8;
                    if (remaining_v >= 8)
                        p_mask = 8'hFF;
                    else
                        p_mask = (8'h01 << remaining_v) - 1'b1;
                    force dut.c2_p_batch_idx = batch_v[1:0];
                    force dut.c2_p_valid_mask = p_mask;
                    @(posedge clk); #1;
                end
                force dut.c2_valid = 1'b0;

                for (batch_v=0; batch_v<4; batch_v=batch_v+1) begin
                    force dut.post_p_batch_idx = batch_v[1:0];
                    #1;
                    remaining_v = pcount_v - batch_v*8;
                    if (remaining_v >= 8) p_mask = 8'hFF;
                    else if (remaining_v > 0) p_mask = (8'h01 << remaining_v) - 1'b1;
                    else p_mask = 8'h00;
                    for (p=0; p<8; p=p+1)
                        for (oc=0; oc<8; oc=oc+1)
                            check32(dut.u_pe_array.pe_psum[p][oc],
                                    p_mask[p] ? 32'd6 : 32'd0,
                                    $sformatf("%s.batch%0d.PE[%0d][%0d]",
                                              test_id,batch_v,p,oc));
                end
            end
            else begin
                if (idx == 24)
                    dut.u_pe_array.g_pe_row[0].g_pe_col[0].u_pe.psum[0] = 32'h7FFF_FF00;
                if (idx == 25)
                    dut.u_pe_array.g_pe_row[0].g_pe_col[0].u_pe.psum[0] = 32'h8000_0100;

                force dut.post_p_batch_idx = 2'd0;
                force dut.c2_valid = 1'b1;
                force dut.c2_p_batch_idx = 2'd0;
                force dut.c2_p_valid_mask = p_mask;
                force dut.c2_ic_valid = 1'b1;
                force dut.c2_oc_valid_mask = oc_mask;
                force dut.c2_last = (idx >= 36 && idx <= 39);

                // Distinct lane patterns make broadcast/mapping bugs observable.
                if (idx == 11 || idx == 13 || idx == 14) begin
                    force dut.c2_input[0]=8'sd1; force dut.c2_input[1]=8'sd2;
                    force dut.c2_input[2]=8'sd3; force dut.c2_input[3]=8'sd4;
                    force dut.c2_input[4]=8'sd5; force dut.c2_input[5]=8'sd6;
                    force dut.c2_input[6]=8'sd7; force dut.c2_input[7]=8'sd8;
                end else begin
                    force dut.c2_input[0]=in_v; force dut.c2_input[1]=in_v;
                    force dut.c2_input[2]=in_v; force dut.c2_input[3]=in_v;
                    force dut.c2_input[4]=in_v; force dut.c2_input[5]=in_v;
                    force dut.c2_input[6]=in_v; force dut.c2_input[7]=in_v;
                end

                if (idx == 12 || idx == 13 || idx == 15) begin
                    force dut.c2_weight[0]=8'sd1; force dut.c2_weight[1]=8'sd2;
                    force dut.c2_weight[2]=8'sd3; force dut.c2_weight[3]=8'sd4;
                    force dut.c2_weight[4]=8'sd5; force dut.c2_weight[5]=8'sd6;
                    force dut.c2_weight[6]=8'sd7; force dut.c2_weight[7]=8'sd8;
                end else begin
                    force dut.c2_weight[0]=wt_v; force dut.c2_weight[1]=wt_v;
                    force dut.c2_weight[2]=wt_v; force dut.c2_weight[3]=wt_v;
                    force dut.c2_weight[4]=wt_v; force dut.c2_weight[5]=wt_v;
                    force dut.c2_weight[6]=wt_v; force dut.c2_weight[7]=wt_v;
                end
                if (idx == 23) begin
                    // Mixed signs: +21 then -15 => +6, proving signed addition
                    // rather than merely another all-negative case.
                    force dut.c2_input[0]=8'sd7; force dut.c2_input[1]=8'sd7;
                    force dut.c2_input[2]=8'sd7; force dut.c2_input[3]=8'sd7;
                    force dut.c2_input[4]=8'sd7; force dut.c2_input[5]=8'sd7;
                    force dut.c2_input[6]=8'sd7; force dut.c2_input[7]=8'sd7;
                    force dut.c2_weight[0]=8'sd3; force dut.c2_weight[1]=8'sd3;
                    force dut.c2_weight[2]=8'sd3; force dut.c2_weight[3]=8'sd3;
                    force dut.c2_weight[4]=8'sd3; force dut.c2_weight[5]=8'sd3;
                    force dut.c2_weight[6]=8'sd3; force dut.c2_weight[7]=8'sd3;
                    @(posedge clk); #1;
                    force dut.c2_input[0]=-8'sd5; force dut.c2_input[1]=-8'sd5;
                    force dut.c2_input[2]=-8'sd5; force dut.c2_input[3]=-8'sd5;
                    force dut.c2_input[4]=-8'sd5; force dut.c2_input[5]=-8'sd5;
                    force dut.c2_input[6]=-8'sd5; force dut.c2_input[7]=-8'sd5;
                    @(posedge clk); #1;
                    expected_v = 6;
                end else begin
                    // V4.17-20 and V4.40 use their earlier dedicated
                    // branches; this isolated PE path commits one token.
                    rep=1;
                    @(posedge clk); #1;

                    if (idx == 11) expected_v = 0; // computed per P below
                    else if (idx == 12) expected_v = 0; // computed per OC below
                    else if (idx == 13 || idx == 14 || idx == 15) expected_v = 0;
                    else expected_v = in_v * wt_v * rep;
                end

                force dut.c2_valid = 1'b0;
                #1;

                for (p=0; p<8; p=p+1) begin
                    for (oc=0; oc<8; oc=oc+1) begin
                        if (p_mask[p] && oc_mask[oc]) begin
                            if ((idx == 24) && (p == 0) && (oc == 0))
                                check32(dut.u_pe_array.pe_psum[p][oc], 32'h7FFF_FF7F,
                                        {test_id,".near_positive_limit"});
                            else if ((idx == 25) && (p == 0) && (oc == 0))
                                check32(dut.u_pe_array.pe_psum[p][oc], 32'h8000_0081,
                                        {test_id,".near_negative_limit"});
                            else begin
                                if (idx == 11) expected_v = (p+1)*5;
                                else if (idx == 12) expected_v = 3*(oc+1);
                                else if (idx == 13) expected_v = (p+1)*(oc+1);
                                else if (idx == 14) expected_v = (p+1)*5;
                                else if (idx == 15) expected_v = 3*(oc+1);
                                check32(dut.u_pe_array.pe_psum[p][oc], expected_v,
                                        $sformatf("%s.PE[%0d][%0d].PSUM",test_id,p,oc));
                            end
                        end else begin
                            check32(dut.u_pe_array.pe_psum[p][oc], 32'd0,
                                    $sformatf("%s.PE[%0d][%0d].masked",test_id,p,oc));
                        end
                    end
                end
            end

            release dut.psum_clear_start;
            release dut.post_p_batch_idx;
            release dut.c2_valid; release dut.c2_p_batch_idx;
            release dut.c2_p_valid_mask; release dut.c2_ic_valid;
            release dut.c2_oc_valid_mask; release dut.c2_last;
            release dut.c2_input[0]; release dut.c2_input[1];
            release dut.c2_input[2]; release dut.c2_input[3];
            release dut.c2_input[4]; release dut.c2_input[5];
            release dut.c2_input[6]; release dut.c2_input[7];
            release dut.c2_weight[0]; release dut.c2_weight[1];
            release dut.c2_weight[2]; release dut.c2_weight[3];
            release dut.c2_weight[4]; release dut.c2_weight[5];
            release dut.c2_weight[6]; release dut.c2_weight[7];

            // V4.26-V4.35 remain PE Array directed P-batch/mask tests.
            // The TB is allowed to drive PE INPUTS (batch/mask); verifying
            // Sequencer-generated requests is a separate boundary, not an
            // extra convolution pass/fail condition for these tests.
            finish_test(test_id);
        end
    endtask

    // ------------------------------------------------------------
    // V5: Controller sticky completion and ownership checks.
    // ------------------------------------------------------------
    task run_v4_1_x;
        run_v4_case(1, "V4.1");
    endtask

    task run_v4_2_x;
        run_v4_case(2, "V4.2");
    endtask

    task run_v4_3_x;
        run_v4_case(3, "V4.3");
    endtask

    task run_v4_4_x;
        run_v4_case(4, "V4.4");
    endtask

    task run_v4_5_128_x_128;
        run_v4_case(5, "V4.5");
    endtask

    task run_v4_6_128_x_127;
        run_v4_case(6, "V4.6");
    endtask

    task run_v4_7_127_x_127;
        run_v4_case(7, "V4.7");
    endtask

    task run_v4_8_zero_input;
        run_v4_case(8, "V4.8");
    endtask

    task run_v4_9_zero_weight;
        run_v4_case(9, "V4.9");
    endtask

    task run_v4_10_single_pe_effective;
        run_v4_case(10, "V4.10");
    endtask

    task run_v4_11_8_p_x_1_oc;
        run_v4_case(11, "V4.11");
    endtask

    task run_v4_12_1_p_x_8_oc;
        run_v4_case(12, "V4.12");
    endtask

    task run_v4_13_full_8x8;
        run_v4_case(13, "V4.13");
    endtask

    task run_v4_14_input_broadcast;
        run_v4_case(14, "V4.14");
    endtask

    task run_v4_15_weight_broadcast;
        run_v4_case(15, "V4.15");
    endtask

    task run_v4_16_psum_clear;
        run_v4_case(16, "V4.16");
    endtask

    task run_v4_17_1_c_block_accumulate;
        run_v4_case(17, "V4.17");
    endtask

    task run_v4_18_2_c_block_accumulate;
        run_v4_case(18, "V4.18");
    endtask

    task run_v4_19_3_c_block_accumulate;
        run_v4_case(19, "V4.19");
    endtask

    task run_v4_20_max_c_block_count;
        run_v4_case(20, "V4.20");
    endtask

    task run_v4_21_negative_psum;
        run_v4_case(21, "V4.21");
    endtask

    task run_v4_22_positive_psum;
        run_v4_case(22, "V4.22");
    endtask

    task run_v4_23_mixed_sign_psum;
        run_v4_case(23, "V4.23");
    endtask

    task run_v4_24_near_int32_positive_limit;
        run_v4_case(24, "V4.24");
    endtask

    task run_v4_25_near_int32_negative_limit;
        run_v4_case(25, "V4.25");
    endtask

    task run_v4_26_p_eq_1;
        run_v4_case(26, "V4.26");
    endtask

    task run_v4_27_p_eq_7;
        run_v4_case(27, "V4.27");
    endtask

    task run_v4_28_p_eq_8;
        run_v4_case(28, "V4.28");
    endtask

    task run_v4_29_p_eq_9;
        run_v4_case(29, "V4.29");
    endtask

    task run_v4_30_p_eq_15;
        run_v4_case(30, "V4.30");
    endtask

    task run_v4_31_p_eq_16;
        run_v4_case(31, "V4.31");
    endtask

    task run_v4_32_p_eq_17;
        run_v4_case(32, "V4.32");
    endtask

    task run_v4_33_p_eq_24;
        run_v4_case(33, "V4.33");
    endtask

    task run_v4_34_p_eq_31;
        run_v4_case(34, "V4.34");
    endtask

    task run_v4_35_p_eq_32;
        run_v4_case(35, "V4.35");
    endtask

    task run_v4_36_c0_last_not_done;
        run_v4_case(36, "V4.36");
    endtask

    task run_v4_37_c1_last_not_done;
        run_v4_case(37, "V4.37");
    endtask

    task run_v4_38_c2_last_not_done;
        run_v4_case(38, "V4.38");
    endtask

    task run_v4_39_final_c3_commit_done;
        run_v4_case(39, "V4.39");
    endtask

    task run_v4_40_pipeline_continuous_valid;
        run_v4_case(40, "V4.40");
    endtask

    task run_v4_41_pipeline_tail_mask;
        run_v4_case(41, "V4.41");
    endtask


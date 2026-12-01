// V2 Memory protocol / handoff / concurrency testcases

    task automatic reset_v2_environment;
        dsram_arready_enable=1'b1;
        dsram_awready_enable=1'b1;
        dsram_wready_enable=1'b1;
        dsram_rvalid_enable=1'b1;
        dsram_random_r_gaps=1'b0;
        dsram_random_w_stalls=1'b0;
        u_reset_driver.assert_reset(5);
        u_reset_driver.release_reset();
        repeat(3) @(negedge clk);
    endtask

// ============================================================
    // V2 helpers: real Memory Engine transactions through npu_top
    // ============================================================

    task automatic wait_for_ar(input int timeout_cycles, input string tag);
        bit found;
        found = 0;
        for (int i=0; i<timeout_cycles; i++) begin
            if (mem_arvalid) begin found=1; break; end
            @(negedge clk);
        end
        if (!found) $fatal(1,"[V2][%s] timeout waiting ARVALID",tag);
    endtask

    task automatic wait_for_aw(input int timeout_cycles, input string tag);
        bit found;
        found = 0;
        for (int i=0; i<timeout_cycles; i++) begin
            if (mem_awvalid) begin found=1; break; end
            @(negedge clk);
        end
        if (!found) $fatal(1,"[V2][%s] timeout waiting AWVALID",tag);
    endtask

    task automatic wait_read_idle(input int timeout_cycles, input string tag);
        bit found;
        found = 0;
        for (int i=0; i<timeout_cycles; i++) begin
            if (dut.u_npu_mem_engine.rd_state_q == 0) begin found=1; break; end
            @(negedge clk);
        end
        if (!found) $fatal(1,"[V2][%s] READ worker did not return IDLE",tag);
    endtask

    task automatic wait_write_idle(input int timeout_cycles, input string tag);
        bit found;
        found = 0;
        for (int i=0; i<timeout_cycles; i++) begin
            if (dut.u_npu_mem_engine.wr_state_q == 0) begin found=1; break; end
            @(negedge clk);
        end
        if (!found) $fatal(1,"[V2][%s] WRITE worker did not return IDLE",tag);
    endtask

    task start_bias_read(
        input logic [7:0] valid_mask,
        input logic [31:0] expected_addr,
        input string tag
    );
        force dut.oc_valid_mask = valid_mask;
        force dut.bias_addr = expected_addr;
        force dut.bias_load_start = 1'b1;
        @(negedge clk);
        wait (dut.u_npu_mem_engine.rd_state_q == 5'd1);
        release dut.bias_load_start;
        wait_for_ar(100,tag);
        check32(mem_araddr, expected_addr,{tag,".ARADDR"});
        check32({16'd0,mem_arlen}, $countones(valid_mask),{tag,".ARLEN"});
    endtask

    task automatic finish_bias_read(input string tag);
        bit done_seen;
        done_seen = 0;
        for (int i=0;i<300;i++) begin
            if(i != 0)
                @(negedge clk);
            if (dut.bias_load_done) done_seen=1;
            if (dut.u_npu_mem_engine.rd_state_q == 0 && done_seen) break;
        end
        if (!done_seen) $fatal(1,"[V2][%s] bias_load_done not observed",tag);
        wait_read_idle(100,tag);
        release dut.oc_valid_mask;
        release dut.bias_addr;
    endtask

    task prep_store(
        input logic [15:0] rows,
        input logic [15:0] cols,
        input logic [7:0] valid_mask,
        input logic [31:0] base_addr,
        input logic bank
    );
        force dut.output_store_bank = bank;
        force dut.output_store_oc_base = 16'd0;
        force dut.output_store_p_tile_oh = 16'd0;
        force dut.output_store_p_tile_ow = 16'd0;
        force dut.output_store_p_tile_h = rows;
        force dut.output_store_p_tile_w = cols;
        force dut.output_store_oc_valid_mask = valid_mask;
        force dut.store_output_addr = base_addr;
        for (int row=0; row<rows; row++) begin
            for (int col=0; col<cols; col++) begin
                if (bank)
                    dut.u_output_buffer.g_obuf_bank[1].u_data_sram.mem[row*cols+col] =
                        64'h8877_6655_4433_2211 ^ (row*cols+col);
                else
                    dut.u_output_buffer.g_obuf_bank[0].u_data_sram.mem[row*cols+col] =
                        64'h8877_6655_4433_2211 ^ (row*cols+col);
            end
        end
    endtask

    task automatic launch_store(input string tag);
        force dut.output_store_start = 1'b1;
        @(negedge clk);
        release dut.output_store_start;
        wait_for_aw(100,tag);
    endtask

    task automatic finish_store(input string tag);
        wait_write_idle(500,tag);
        release dut.output_store_bank;
        release dut.output_store_oc_base;
        release dut.output_store_p_tile_oh;
        release dut.output_store_p_tile_ow;
        release dut.output_store_p_tile_h;
        release dut.output_store_p_tile_w;
        release dut.output_store_oc_valid_mask;
        release dut.store_output_addr;
    endtask

    task automatic wait_r_handshakes(input int expected, input int timeout_cycles, input string tag);
        int count;
        logic hold_active;
        logic [31:0] held_data;
        logic held_last;
        count=0;
        hold_active=1'b0;
        for (int i=0;i<timeout_cycles;i++) begin
            @(posedge clk);
            if (hold_active) begin
                check1(mem_rvalid,1'b1,{tag,".RVALID_held"});
                check32(mem_rdata,held_data,{tag,".RDATA_held"});
                check1(mem_rlast,held_last,{tag,".RLAST_held"});
            end
            if (mem_rvalid && !mem_rready) begin
                if (!hold_active) begin
                    held_data=mem_rdata;
                    held_last=mem_rlast;
                end
                hold_active=1'b1;
            end else begin
                hold_active=1'b0;
            end
            if (mem_rvalid && mem_rready) begin
                check1(mem_rlast,(count == expected-1),
                       $sformatf("%s.RLAST_beat%0d",tag,count));
                count++;
            end
            if (count==expected) break;
        end
        if (count!=expected) $fatal(1,"[V2][%s] R handshakes=%0d expected=%0d",tag,count,expected);
    endtask

    task automatic wait_w_handshakes(input int expected, input int timeout_cycles, input string tag);
        int count;
        logic hold_active;
        logic [31:0] held_data;
        logic [3:0] held_strb;
        logic held_last;
        count=0;
        hold_active=1'b0;
        for (int i=0;i<timeout_cycles;i++) begin
            @(posedge clk);
            if (hold_active) begin
                check1(mem_wvalid,1'b1,{tag,".WVALID_held"});
                check32(mem_wdata,held_data,{tag,".WDATA_held"});
                check32({28'd0,mem_wstrb},{28'd0,held_strb},{tag,".WSTRB_held"});
                check1(mem_wlast,held_last,{tag,".WLAST_held"});
            end
            if (mem_wvalid && !mem_wready) begin
                if (!hold_active) begin
                    held_data=mem_wdata;
                    held_strb=mem_wstrb;
                    held_last=mem_wlast;
                end
                hold_active=1'b1;
            end else begin
                hold_active=1'b0;
            end
            if (mem_wvalid && mem_wready) begin
                check1(mem_wlast,(count == expected-1),
                       $sformatf("%s.WLAST_beat%0d",tag,count));
                count++;
            end
            if (count==expected) break;
        end
        if (count!=expected) $fatal(1,"[V2][%s] W handshakes=%0d expected=%0d",tag,count,expected);
    endtask

    // ------------------------------------------------------------
    // V2.1 - V2.12 READ channel
    // ------------------------------------------------------------

    task automatic run_v2_1_ar_immediate_accept;
        $display("[TEST][V2.1] AR Immediate Accept");
        reset_v2_environment();
        dsram_arready_enable=1; dsram_rvalid_enable=1;
        start_bias_read(8'hFF,32'h0000_1000,"V2.1");
        check1(mem_arready,1'b1,"V2.1.ARREADY_immediate");
        finish_bias_read("V2.1");
        finish_test("V2.1");
    endtask

    task automatic run_v2_2_ar_stall_one;
        $display("[TEST][V2.2] AR Stall 1 Cycle");
        reset_v2_environment();
        dsram_arready_enable=0; dsram_rvalid_enable=1;
        force dut.oc_valid_mask=8'hFF; force dut.bias_addr=32'h1000;
        force dut.bias_load_start=1;
        @(negedge clk); wait(dut.u_npu_mem_engine.rd_state_q==5'd1);
        release dut.bias_load_start;
        wait_for_ar(100,"V2.2");
        check1(mem_arready,1'b0,"V2.2.ARREADY_low");
        repeat(1) @(negedge clk);
        check1(mem_arvalid,1'b1,"V2.2.ARVALID_held");
        check32(mem_araddr,32'h1000,"V2.2.ARADDR_held");
        check32({16'd0,mem_arlen},32'd8,"V2.2.ARLEN_held");
        dsram_arready_enable=1;
        @(negedge clk);
        finish_bias_read("V2.2");
        finish_test("V2.2");
    endtask

    task automatic run_v2_3_ar_stall_long;
        $display("[TEST][V2.3] AR Stall Long");
        reset_v2_environment();
        dsram_arready_enable=0; dsram_rvalid_enable=1;
        force dut.oc_valid_mask=8'hFF; force dut.bias_addr=32'h1100;
        force dut.bias_load_start=1;
        @(negedge clk); wait(dut.u_npu_mem_engine.rd_state_q==5'd1);
        release dut.bias_load_start;
        wait_for_ar(100,"V2.3");
        repeat(25) begin
            @(negedge clk);
            check1(mem_arvalid,1'b1,"V2.3.ARVALID_during_stall");
            check32(mem_araddr,32'h1100,"V2.3.ARADDR_stable");
            check32({16'd0,mem_arlen},32'd8,"V2.3.ARLEN_stable");
        end
        dsram_arready_enable=1;
        @(negedge clk);
        finish_bias_read("V2.3");
        finish_test("V2.3");
    endtask

    task automatic run_v2_4_consecutive_read_transactions;
        $display("[TEST][V2.4] Consecutive Read Transactions");
        reset_v2_environment();
        dsram_arready_enable=1; dsram_rvalid_enable=1;
        start_bias_read(8'hFF,32'h1200,"V2.4.first");
        finish_bias_read("V2.4.first");
        start_bias_read(8'h0F,32'h1240,"V2.4.second");
        finish_bias_read("V2.4.second");
        finish_test("V2.4");
    endtask

    task automatic run_v2_5_ar_payload_stability;
        $display("[TEST][V2.5] AR Payload Stability");
        reset_v2_environment();
        dsram_arready_enable=0; dsram_rvalid_enable=1;
        force dut.oc_valid_mask=8'h3F; force dut.bias_addr=32'h1300;
        force dut.bias_load_start=1;
        @(negedge clk); wait(dut.u_npu_mem_engine.rd_state_q==5'd1);
        release dut.bias_load_start;
        wait_for_ar(100,"V2.5");
        repeat(40) begin
            @(negedge clk);
            check1(mem_arvalid,1'b1,"V2.5.ARVALID");
            check32(mem_araddr,32'h1300,"V2.5.ARADDR");
            check32({16'd0,mem_arlen},32'd6,"V2.5.ARLEN");
        end
        dsram_arready_enable=1;
        @(negedge clk);
        finish_bias_read("V2.5");
        finish_test("V2.5");
    endtask

    task automatic run_v2_6_continuous_rvalid;
        $display("[TEST][V2.6] Continuous RVALID");
        reset_v2_environment();
        dsram_arready_enable=1; dsram_rvalid_enable=1; dsram_random_r_gaps=0;
        for (int lane=0; lane<8; lane++)
            u_dsram_model.mem[(32'h1400>>2)+lane] = 32'hA600_0000 | lane;
        start_bias_read(8'hFF,32'h1400,"V2.6");
        wait_r_handshakes(8,300,"V2.6");
        finish_bias_read("V2.6");
        for (int lane=0; lane<8; lane++)
            check32(dut.bias_data[lane],32'hA600_0000 | lane,
                    $sformatf("V2.6.bias_lane%0d",lane));
        finish_test("V2.6");
    endtask

    task automatic run_v2_7_random_rvalid_gaps;
        $display("[TEST][V2.7] Random RVALID Gaps");
        reset_v2_environment();
        dsram_arready_enable=1; dsram_rvalid_enable=1; dsram_random_r_gaps=1;
        for (int lane=0; lane<8; lane++)
            u_dsram_model.mem[(32'h1500>>2)+lane] = 32'hA700_0000 | lane;
        start_bias_read(8'hFF,32'h1500,"V2.7");
        wait_r_handshakes(8,500,"V2.7");
        finish_bias_read("V2.7");
        for (int lane=0; lane<8; lane++)
            check32(dut.bias_data[lane],32'hA700_0000 | lane,
                    $sformatf("V2.7.bias_lane%0d",lane));
        dsram_random_r_gaps=0;
        finish_test("V2.7");
    endtask

    task automatic run_v2_8_single_beat_read;
        $display("[TEST][V2.8] Single-beat Read");
        reset_v2_environment();
        dsram_arready_enable=1; dsram_rvalid_enable=1;
        u_dsram_model.mem[32'h1600>>2] = 32'hA800_0055;
        start_bias_read(8'h01,32'h1600,"V2.8");
        check32({16'd0,mem_arlen},32'd1,"V2.8.ARLEN_one");
        wait_r_handshakes(1,100,"V2.8");
        finish_bias_read("V2.8");
        check32(dut.bias_data[0],32'hA800_0055,"V2.8.single_beat_data");
        finish_test("V2.8");
    endtask

    task automatic run_v2_9_multi_beat_read;
        $display("[TEST][V2.9] Multi-beat Read");
        reset_v2_environment();
        dsram_arready_enable=1; dsram_rvalid_enable=1;
        for (int lane=0; lane<8; lane++)
            u_dsram_model.mem[(32'h1700>>2)+lane] = 32'hA900_1000 | lane;
        start_bias_read(8'hFF,32'h1700,"V2.9");
        wait_r_handshakes(8,300,"V2.9");
        finish_bias_read("V2.9");
        for (int lane=0; lane<8; lane++)
            check32(dut.bias_data[lane],32'hA900_1000 | lane,
                    $sformatf("V2.9.beat%0d_to_lane%0d",lane,lane));
        finish_test("V2.9");
    endtask

    task automatic run_v2_10_rlast_exact_final;
        $display("[TEST][V2.10] RLAST Exact Final Beat");
        reset_v2_environment();
        dsram_arready_enable=1; dsram_rvalid_enable=1;
        start_bias_read(8'h2D,32'h1800,"V2.10");
        wait_r_handshakes(4,200,"V2.10");
        finish_bias_read("V2.10");
        finish_test("V2.10");
    endtask

    task automatic run_v2_11_read_data_hold;
        logic [31:0] held_rdata;
        $display("[TEST][V2.11] Read Data Hold");
        reset_v2_environment();
        dsram_arready_enable=1; dsram_rvalid_enable=1;
        force dut.oc_valid_mask=8'h01; force dut.bias_addr=32'h1900;
        force dut.bias_load_start=1;
        @(negedge clk); wait(dut.u_npu_mem_engine.rd_state_q==5'd1);
        release dut.bias_load_start;
        wait_for_ar(100,"V2.11");
        force dut.u_npu_mem_engine.mem_rready =1'b0;
        //@(negedge clk);
        wait(mem_rvalid);
        check1(dut.u_npu_mem_engine.mem_rready, 1'b0, "V2.11.RREADY_forced_low");
        held_rdata = mem_rdata;
        repeat(5) begin
            @(negedge clk);
            check1(mem_rvalid,1'b1,"V2.11.RVALID_held");
            check32(mem_rdata,held_rdata,"V2.11.RDATA_stable");
            check1(mem_rlast,1'b1,"V2.11.RLAST_stable");
        end
        force dut.u_npu_mem_engine.mem_rready =1'b1;
        release dut.u_npu_mem_engine.mem_rready;
        wait_r_handshakes(1,100,"V2.11");
        finish_bias_read("V2.11");
        finish_test("V2.11");
    endtask


    task automatic run_v2_12_read_burst_boundary;
        $display("[TEST][V2.12] Read Burst Boundary");
        reset_v2_environment();
        dsram_arready_enable=1; dsram_rvalid_enable=1;
        start_bias_read(8'hFF,32'h1A00,"V2.12.first");
        finish_bias_read("V2.12.first");
        start_bias_read(8'h03,32'h1A40,"V2.12.second");
        finish_bias_read("V2.12.second");
        finish_test("V2.12");
    endtask

    // ------------------------------------------------------------
    // V2.13 - V2.22 WRITE channel
    // ------------------------------------------------------------

    task automatic run_v2_13_aw_immediate_accept;
        $display("[TEST][V2.13] AW Immediate Accept");
        reset_v2_environment();
        dsram_awready_enable=1; dsram_wready_enable=1;
        prep_store(1,1,8'hFF,32'h0000_4000,1'b0);
        launch_store("V2.13");
        check1(mem_awready,1'b1,"V2.13.AWREADY_immediate");
        check32(mem_awaddr,32'h0000_4000,"V2.13.AWADDR");
        check32({16'd0,mem_awlen},32'd2,"V2.13.AWLEN");
        wait_w_handshakes(2,100,"V2.13");
        finish_store("V2.13");
        finish_test("V2.13");
    endtask

    task automatic run_v2_14_aw_stall;
        $display("[TEST][V2.14] AW Stall");
        reset_v2_environment();
        dsram_awready_enable=0; dsram_wready_enable=1;
        prep_store(1,1,8'hFF,32'h4100,1'b0);
        force dut.output_store_start=1;
        @(negedge clk); release dut.output_store_start;
        wait_for_aw(100,"V2.14");
        repeat(1) @(negedge clk);
        check1(mem_awvalid,1'b1,"V2.14.AWVALID_held");
        check32(mem_awaddr,32'h4100,"V2.14.AWADDR_stable");
        check32({16'd0,mem_awlen},32'd2,"V2.14.AWLEN_stable");
        dsram_awready_enable=1;
        wait_w_handshakes(2,200,"V2.14");
        finish_store("V2.14");
        finish_test("V2.14");
    endtask

    task automatic run_v2_15_long_aw_stall;
        $display("[TEST][V2.15] Long AW Stall");
        reset_v2_environment();
        dsram_awready_enable=0; dsram_wready_enable=1;
        prep_store(1,2,8'hFF,32'h4200,1'b0);
        force dut.output_store_start=1;
        @(negedge clk); release dut.output_store_start;
        wait_for_aw(100,"V2.15");
        repeat(30) begin
            @(negedge clk);
            check1(mem_awvalid,1'b1,"V2.15.AWVALID_during_stall");
            check32(mem_awaddr,32'h4200,"V2.15.AWADDR_stable");
            check32({16'd0,mem_awlen},32'd4,"V2.15.AWLEN_stable");
            check1(mem_wvalid,1'b0,"V2.15.no_W_before_AW_accept");
        end
        dsram_awready_enable=1;
        wait_w_handshakes(4,300,"V2.15");
        finish_store("V2.15");
        finish_test("V2.15");
    endtask

    task automatic run_v2_16_consecutive_aw;
        logic [31:0] aw_addr0, aw_addr1;
        logic [15:0] aw_len0, aw_len1;
        integer aw_count;
        $display("[TEST][V2.16] Consecutive AW");
        reset_v2_environment();
        dsram_awready_enable=1; dsram_wready_enable=1;
        prep_store(2,1,8'hFF,32'h4300,1'b0);
        release dut.store_output_addr;
        force dut.run_output_base=32'h4300;
        force dut.run_output_h=16'd2;
        force dut.run_output_w=16'd1;
        launch_store("V2.16");
        aw_count=0; aw_addr0='0; aw_addr1='0; aw_len0='0; aw_len1='0;
        for (int i=0;i<400;i++) begin
            @(posedge clk);
            if (mem_awvalid && mem_awready) begin
                if (aw_count==0) begin aw_addr0=mem_awaddr; aw_len0=mem_awlen; end
                if (aw_count==1) begin aw_addr1=mem_awaddr; aw_len1=mem_awlen; end
                aw_count++;
            end
            if ((aw_count==2) && (dut.u_npu_mem_engine.wr_state_q==0)) break;
        end
        check32(aw_count,32'd2,"V2.16.exact_two_AW_transactions");
        check32(aw_addr0,32'h4300,"V2.16.row0_AWADDR");
        check32(aw_addr1,32'h4308,"V2.16.row1_AWADDR");
        check32({16'd0,aw_len0},32'd2,"V2.16.row0_AWLEN");
        check32({16'd0,aw_len1},32'd2,"V2.16.row1_AWLEN");
        finish_store("V2.16");
        release dut.run_output_base; release dut.run_output_h; release dut.run_output_w;
        finish_test("V2.16");
    endtask

    task automatic run_v2_17_wready_always_high;
        $display("[TEST][V2.17] WREADY Always High");
        reset_v2_environment();
        dsram_awready_enable=1; dsram_wready_enable=1; dsram_random_w_stalls=0;
        prep_store(1,2,8'hFF,32'h4400,1'b0);
        launch_store("V2.17");
        wait_w_handshakes(4,300,"V2.17");
        finish_store("V2.17");
        check32(u_dsram_model.mem[32'h4400>>2],32'h4433_2211,"V2.17.entry0_low");
        check32(u_dsram_model.mem[(32'h4400>>2)+1],32'h8877_6655,"V2.17.entry0_high");
        check32(u_dsram_model.mem[(32'h4400>>2)+2],32'h4433_2210,"V2.17.entry1_low");
        check32(u_dsram_model.mem[(32'h4400>>2)+3],32'h8877_6655,"V2.17.entry1_high");
        finish_test("V2.17");
    endtask

    task automatic run_v2_18_wready_random_stall;
        $display("[TEST][V2.18] WREADY Random Stall");
        reset_v2_environment();
        dsram_awready_enable=1; dsram_wready_enable=1; dsram_random_w_stalls=1;
        prep_store(1,2,8'hFF,32'h4500,1'b0);
        launch_store("V2.18");
        wait_w_handshakes(4,1000,"V2.18");
        finish_store("V2.18");
        check32(u_dsram_model.mem[32'h4500>>2],32'h4433_2211,"V2.18.entry0_low");
        check32(u_dsram_model.mem[(32'h4500>>2)+1],32'h8877_6655,"V2.18.entry0_high");
        check32(u_dsram_model.mem[(32'h4500>>2)+2],32'h4433_2210,"V2.18.entry1_low");
        check32(u_dsram_model.mem[(32'h4500>>2)+3],32'h8877_6655,"V2.18.entry1_high");
        dsram_random_w_stalls=0;
        finish_test("V2.18");
    endtask

    task automatic run_v2_19_wlast_exact_final;
        $display("[TEST][V2.19] WLAST Exact Final Beat");
        reset_v2_environment();
        dsram_awready_enable=1; dsram_wready_enable=1;
        prep_store(1,3,8'hFF,32'h4600,1'b0);
        launch_store("V2.19");
        wait_w_handshakes(6,500,"V2.19");
        finish_store("V2.19");
        finish_test("V2.19");
    endtask

    task automatic run_v2_20_wstrb_functional;
        logic [31:0] before_lo, before_hi;
        $display("[TEST][V2.20] WSTRB Functional");
        reset_v2_environment();
        dsram_awready_enable=1; dsram_wready_enable=1;
        u_dsram_model.mem[32'h4700>>2]=32'hAABB_CCDD;
        u_dsram_model.mem[(32'h4700>>2)+1]=32'h1122_3344;
        prep_store(1,1,8'b0000_0101,32'h4700,1'b0);
        launch_store("V2.20");
        wait_w_handshakes(2,200,"V2.20");
        finish_store("V2.20");
        check32(u_dsram_model.mem[32'h4700>>2],32'hAA33_CC11,"V2.20.low_word_byte_enable");
        check32(u_dsram_model.mem[(32'h4700>>2)+1],32'h1122_3344,"V2.20.high_word_disabled");
        finish_test("V2.20");
    endtask

    task automatic run_v2_21_low_high_ordering;
        $display("[TEST][V2.21] Low32 / High32 Ordering");
        reset_v2_environment();
        dsram_awready_enable=1; dsram_wready_enable=1;
        prep_store(1,1,8'hFF,32'h4800,1'b0);
        dut.u_output_buffer.g_obuf_bank[0].u_data_sram.mem[0]=64'h8877_6655_4433_2211;
        launch_store("V2.21");
        wait_w_handshakes(2,200,"V2.21");
        finish_store("V2.21");
        check32(u_dsram_model.mem[32'h4800>>2],32'h4433_2211,"V2.21.low32_first");
        check32(u_dsram_model.mem[(32'h4800>>2)+1],32'h8877_6655,"V2.21.high32_second");
        finish_test("V2.21");
    endtask

    task automatic run_v2_22_row_to_row_store;
        logic [31:0] first_awaddr;
        logic [31:0] second_awaddr;
        int aw_seen;
        logic [15:0] first_awlen;
        logic [15:0] second_awlen;
        $display("[TEST][V2.22] Row-to-row Store");
        reset_v2_environment();
        dsram_awready_enable=1'b1; dsram_wready_enable=1'b1;
        prep_store(2,2,8'hFF,32'h4900,1'b0);
        release dut.store_output_addr;
        force dut.run_output_base=32'h4900;
        force dut.run_output_h=16'd2;
        force dut.run_output_w=16'd4;
        launch_store("V2.22");
        aw_seen=0;
        first_awaddr='0;
        second_awaddr='0;
        first_awlen='0;
        second_awlen='0;
        for (int i=0;i<1000;i++) begin
            @(posedge clk);
            if (mem_awvalid && mem_awready) begin
                if (aw_seen==0) begin
                    first_awaddr=mem_awaddr;
                    first_awlen=mem_awlen;
                end else if (aw_seen==1) begin
                    second_awaddr=mem_awaddr;
                    second_awlen=mem_awlen;
                end
                aw_seen++;
            end
            if ((aw_seen==2) && (dut.u_npu_mem_engine.wr_state_q==4'd0))
                break;
        end
        if (aw_seen!=2)
            $fatal(1,"[V2.22] AW transaction count=%0d expected=2",aw_seen);
        check32(first_awaddr,32'h4900,"V2.22.row0_address");
        check32(second_awaddr,32'h4920,"V2.22.row1_address");
        check32({16'd0,first_awlen},32'd4,"V2.22.row0_burst_length");
        check32({16'd0,second_awlen},32'd4,"V2.22.row1_burst_length");
        finish_store("V2.22");
        release dut.run_output_base;
        release dut.run_output_h;
        release dut.run_output_w;
        finish_test("V2.22");
    endtask


    // ------------------------------------------------------------
    // V2.23-V2.30 shared handoff/concurrency helpers
    // Static tasks are intentional: ModelSim 10.5b does not allow
    // automatic task arguments on the RHS of force statements.
    // ------------------------------------------------------------

    task start_input_read(input logic [31:0] input_addr, input string tag);
        force dut.run_input_h = 16'd1;
        force dut.run_input_w = 16'd1;
        force dut.run_stride_h = 8'd1;
        force dut.run_stride_w = 8'd1;
        force dut.run_kernel_h = 8'd1;
        force dut.run_kernel_w = 8'd1;
        force dut.current_p_tile_h = 16'd1;
        force dut.current_p_tile_w = 16'd1;
        force dut.input_union_h = 32'd1;
        force dut.input_union_w = 32'd1;
        force dut.input_union_origin_h = 32'sd0;
        force dut.input_union_origin_w = 32'sd0;
        force dut.input_in_bounds = 1'b1;
        force dut.input_native_addr = input_addr;
        force dut.run_input_rgb888_en = 1'b0;
        force dut.load_bank = 1'b0;
        force dut.input_load_start = 1'b1;
        @(negedge clk);
        wait (dut.u_npu_mem_engine.rd_state_q != 5'd0);
        release dut.input_load_start;
        wait_for_ar(200,tag);
        check32(mem_araddr,input_addr,{tag,".ARADDR"});
        check32({16'd0,mem_arlen},32'd2,{tag,".ARLEN_two_native_halves"});
    endtask

    task finish_input_read(input logic [31:0] expected_low,
                           input logic [31:0] expected_high,
                           input string tag);
        int write_count;
        bit done_seen;
        logic [31:0] captured_low;
        logic [31:0] captured_high;
        write_count = 0;
        done_seen = 0;
        captured_low = '0;
        captured_high = '0;
        for (int i=0; i<400; i++) begin
            @(posedge clk);
            if (dut.ibuf_we) begin
                if (write_count == 0) captured_low = dut.ibuf_wdata;
                else if (write_count == 1) captured_high = dut.ibuf_wdata;
                write_count++;
            end
            if (dut.input_load_done) done_seen = 1;
            if (done_seen && (dut.u_npu_mem_engine.rd_state_q == 5'd0))
                break;
        end
        if (!done_seen)
            $fatal(1,"[V2][%s] input_load_done not observed",tag);
        if (write_count != 2)
            $fatal(1,"[V2][%s] IBUF write count=%0d expected=2",tag,write_count);
        check32(captured_low,expected_low,{tag,".IBUF_low32"});
        check32(captured_high,expected_high,{tag,".IBUF_high32"});
        check1(dut.u_npu_mem_engine.rd_cmd_q == 2'd2,1'b1,{tag,".read_owner_input"});
        wait_read_idle(100,tag);
        release dut.run_input_h;
        release dut.run_input_w;
        release dut.run_stride_h;
        release dut.run_stride_w;
        release dut.run_kernel_h;
        release dut.run_kernel_w;
        release dut.current_p_tile_h;
        release dut.current_p_tile_w;
        release dut.input_union_h;
        release dut.input_union_w;
        release dut.input_union_origin_h;
        release dut.input_union_origin_w;
        release dut.input_in_bounds;
        release dut.input_native_addr;
        release dut.run_input_rgb888_en;
        release dut.load_bank;
    endtask

    task start_weight_read(input logic [31:0] weight_start_addr, input string tag);
        force dut.run_input_c = 16'd8;
        force dut.run_kernel_h = 8'd1;
        force dut.run_kernel_w = 8'd1;
        force dut.run_weight_residency_en = 1'b0;
        force dut.load_c_base = 16'd0;
        force dut.load_bank = 1'b0;
        force dut.weight_addr = weight_start_addr;
        force dut.weight_load_start = 1'b1;
        @(negedge clk);
        wait (dut.u_npu_mem_engine.rd_state_q != 5'd0);
        release dut.weight_load_start;
        wait_for_ar(200,tag);
        check32(mem_araddr,weight_start_addr,{tag,".ARADDR"});
        check32({16'd0,mem_arlen},32'd16,{tag,".ARLEN_8_IC_x_8_OC"});
    endtask

    task finish_weight_read(input string tag);
        int write_count;
        bit done_seen;
        write_count = 0;
        done_seen = 0;
        for (int i=0; i<600; i++) begin
            @(posedge clk);
            if (dut.wbuf_we) begin
                write_count++;
                check32({24'd0,dut.wbuf_bank_we},32'hFF,{tag,".WBUF_all_OC_banks"});
                if (write_count == 1) begin
                    check32({24'd0,dut.wbuf_wdata[0]},32'h00,{tag,".WBUF_OC0"});
                    check32({24'd0,dut.wbuf_wdata[1]},32'h01,{tag,".WBUF_OC1"});
                    check32({24'd0,dut.wbuf_wdata[2]},32'h02,{tag,".WBUF_OC2"});
                    check32({24'd0,dut.wbuf_wdata[3]},32'h03,{tag,".WBUF_OC3"});
                    check32({24'd0,dut.wbuf_wdata[4]},32'h04,{tag,".WBUF_OC4"});
                    check32({24'd0,dut.wbuf_wdata[5]},32'h05,{tag,".WBUF_OC5"});
                    check32({24'd0,dut.wbuf_wdata[6]},32'h06,{tag,".WBUF_OC6"});
                    check32({24'd0,dut.wbuf_wdata[7]},32'h07,{tag,".WBUF_OC7"});
                end
            end
            if (dut.weight_load_done) done_seen = 1;
            if (done_seen && (dut.u_npu_mem_engine.rd_state_q == 5'd0))
                break;
        end
        if (!done_seen)
            $fatal(1,"[V2][%s] weight_load_done not observed",tag);
        if (write_count != 8)
            $fatal(1,"[V2][%s] WBUF write count=%0d expected=8",tag,write_count);
        check1(dut.u_npu_mem_engine.rd_cmd_q == 2'd3,1'b1,{tag,".read_owner_weight"});
        wait_read_idle(100,tag);
        release dut.run_input_c;
        release dut.run_kernel_h;
        release dut.run_kernel_w;
        release dut.run_weight_residency_en;
        release dut.load_c_base;
        release dut.load_bank;
        release dut.weight_addr;
    endtask

    task preload_weight_pattern(input logic [31:0] base_addr);
        for (int wi=0; wi<16; wi++)
            u_dsram_model.mem[(base_addr >> 2)+wi] =
                32'h0302_0100 + (wi * 32'h0404_0404);
    endtask

    task automatic wait_rw_handshakes(input int expected_r,
                                       input int expected_w,
                                       input int timeout_cycles,
                                       input string tag);
        int r_count;
        int w_count;
        bit bias_done_seen;
        r_count = 0;
        w_count = 0;
        bias_done_seen = 0;
        for (int i=0; i<timeout_cycles; i++) begin
            @(posedge clk);
            if (mem_rvalid && mem_rready) r_count++;
            if (mem_wvalid && mem_wready) w_count++;
            if (dut.bias_load_done) bias_done_seen = 1;
            if ((r_count == expected_r) && (w_count == expected_w))
                break;
        end
        if (r_count != expected_r)
            $fatal(1,"[V2][%s] R handshakes=%0d expected=%0d",tag,r_count,expected_r);
        if (w_count != expected_w)
            $fatal(1,"[V2][%s] W handshakes=%0d expected=%0d",tag,w_count,expected_w);
        if (!bias_done_seen)
            $fatal(1,"[V2][%s] bias_load_done not observed",tag);
    endtask

    // ------------------------------------------------------------
    // V2.23 Bias -> Input handoff
    // ------------------------------------------------------------
    task automatic run_v2_23_bias_to_input_handoff;
        $display("[TEST][V2.23] Bias -> Input Read Worker Handoff");
        reset_v2_environment();
        u_dsram_model.mem[32'h5100>>2] = 32'hB1A5_0001;
        u_dsram_model.mem[(32'h5100>>2)+1] = 32'hB1A5_0002;
        u_dsram_model.mem[32'h5200>>2] = 32'hA1B2_C3D4;
        u_dsram_model.mem[(32'h5200>>2)+1] = 32'hE5F6_0718;

        start_bias_read(8'h03,32'h5100,"V2.23.bias");
        finish_bias_read("V2.23.bias");
        check1(dut.u_npu_mem_engine.rd_state_q == 5'd0,1'b1,"V2.23.bias_worker_idle");

        start_input_read(32'h5200,"V2.23.input");
        finish_input_read(32'hA1B2_C3D4,32'hE5F6_0718,"V2.23.input");
        check1(dut.u_npu_mem_engine.rd_state_q == 5'd0,1'b1,"V2.23.input_worker_idle");
        finish_test("V2.23");
    endtask

    // ------------------------------------------------------------
    // V2.24 Input -> Weight handoff
    // ------------------------------------------------------------
    task automatic run_v2_24_input_to_weight_handoff;
        integer input_writes;
        integer weight_writes;
        integer weight_done_count;
        logic weight_seen_active;
        $display("[TEST][V2.24] Input -> Weight Read Worker Handoff");
        reset_v2_environment();
        u_dsram_model.mem[32'h5300>>2] = 32'hA1B2_C3D4;
        u_dsram_model.mem[(32'h5300>>2)+1] = 32'hE5F6_0718;
        preload_weight_pattern(32'h5400);

        // Start Input first and keep Weight request asserted while the shared
        // Read Worker is still owned by Input.
        start_input_read(32'h5300,"V2.24.input");
        force dut.run_input_c = 16'd8;
        force dut.run_kernel_h = 8'd1;
        force dut.run_kernel_w = 8'd1;
        force dut.run_weight_residency_en = 1'b0;
        force dut.load_c_base = 16'd0;
        force dut.load_bank = 1'b0;
        force dut.weight_addr = 32'h5400;
        force dut.weight_load_start = 1'b1;

        input_writes = 0;
        weight_writes = 0;
        weight_done_count = 0;
        weight_seen_active = 1'b0;
        for (int i=0; i<900; i++) begin
            @(posedge clk); #1;
            if (dut.ibuf_we) input_writes = input_writes + 1;
            if (dut.wbuf_we) weight_writes = weight_writes + 1;
            if (dut.u_npu_mem_engine.rd_cmd_q == 2'd3) begin
                weight_seen_active = 1'b1;
                release dut.weight_load_start;
            end
            if (dut.weight_load_done) weight_done_count = weight_done_count + 1;
            if (weight_seen_active && dut.weight_load_done && dut.u_npu_mem_engine.rd_state_q == 0)
                break;
        end

        check32(input_writes,32'd2,"V2.24.input_exact_two_ibuf_writes");
        check1(weight_seen_active,1'b1,"V2.24.held_weight_request_accepted_after_input");
        check32(weight_writes,32'd8,"V2.24.weight_exact_eight_wbuf_writes");
        check32(weight_done_count,32'd1,"V2.24.weight_completed_once");
        check1(dut.u_npu_mem_engine.rd_state_q == 0,1'b1,"V2.24.worker_idle_after_handoff");

        release dut.run_input_h; release dut.run_input_w;
        release dut.run_stride_h; release dut.run_stride_w;
        release dut.current_p_tile_h; release dut.current_p_tile_w;
        release dut.input_union_h; release dut.input_union_w;
        release dut.input_union_origin_h; release dut.input_union_origin_w;
        release dut.input_in_bounds; release dut.input_native_addr;
        release dut.run_input_rgb888_en;
        release dut.run_input_c; release dut.run_kernel_h; release dut.run_kernel_w;
        release dut.run_weight_residency_en; release dut.load_c_base;
        release dut.load_bank; release dut.weight_addr; release dut.weight_load_start;
        finish_test("V2.24");
    endtask

    // ------------------------------------------------------------
    // V2.25 Weight -> Input handoff
    // ------------------------------------------------------------
    task automatic run_v2_25_weight_to_input_handoff;
        $display("[TEST][V2.25] Weight -> Input Read Worker Handoff");
        reset_v2_environment();
        preload_weight_pattern(32'h5500);
        u_dsram_model.mem[32'h5600>>2] = 32'h1122_3344;
        u_dsram_model.mem[(32'h5600>>2)+1] = 32'h5566_7788;

        start_weight_read(32'h5500,"V2.25.weight");
        finish_weight_read("V2.25.weight");
        check1(dut.u_npu_mem_engine.rd_state_q == 5'd0,1'b1,"V2.25.weight_worker_idle");

        start_input_read(32'h5600,"V2.25.input");
        finish_input_read(32'h1122_3344,32'h5566_7788,"V2.25.input");
        check1(dut.u_npu_mem_engine.rd_state_q == 5'd0,1'b1,"V2.25.input_worker_idle");
        finish_test("V2.25");
    endtask

    // ------------------------------------------------------------
    // V2.26 Read + Write concurrent
    // ------------------------------------------------------------
    task automatic run_v2_26_read_write_concurrent;
        $display("[TEST][V2.26] Read + Write Concurrent");
        reset_v2_environment();
        dsram_rvalid_enable=1'b0;
        u_dsram_model.mem[32'h5700>>2] = 32'h1000_0001;
        prep_store(1,1,8'hFF,32'h5800,1'b0);
        start_bias_read(8'hFF,32'h5700,"V2.26.read");
        @(posedge clk); #1;
        check1(u_dsram_model.rd_active_q,1'b1,"V2.26.read_active_during_write");
        @(negedge clk)
        launch_store("V2.26.write");
        wait_w_handshakes(2,300,"V2.26.write");
        finish_store("V2.26.write");
        check32(u_dsram_model.mem[32'h5800>>2],32'h4433_2211,"V2.26.store_low_word");
        check32(u_dsram_model.mem[(32'h5800>>2)+1],32'h8877_6655,"V2.26.store_high_word");
        check1(u_dsram_model.rd_active_q,1'b1,"V2.26.read_not_blocked_by_write");
        dsram_rvalid_enable=1'b1;
        finish_bias_read("V2.26.read");
        check1(dut.u_npu_mem_engine.wr_state_q == 4'd0,1'b1,"V2.26.write_idle");
        finish_test("V2.26");
    endtask

    // ------------------------------------------------------------
    // V2.27 Read address stalled while Write completes
    // ------------------------------------------------------------
    task automatic run_v2_27_read_stalled_write_running;
        $display("[TEST][V2.27] Read Stalled, Write Running");
        reset_v2_environment();
        dsram_arready_enable=1'b0;
        prep_store(1,1,8'hFF,32'h5A00,1'b0);
        force dut.oc_valid_mask=8'hFF;
        force dut.bias_addr=32'h5900;
        force dut.bias_load_start=1'b1;
        @(negedge clk);
        wait(dut.u_npu_mem_engine.rd_state_q == 5'd1);
        release dut.bias_load_start;
        wait_for_ar(100,"V2.27.read");
        repeat(3) begin
            @(negedge clk);
            check1(mem_arvalid,1'b1,"V2.27.ARVALID_stalled");
            check32(mem_araddr,32'h5900,"V2.27.ARADDR_stable");
        end
        launch_store("V2.27.write");
        wait_w_handshakes(2,300,"V2.27.write");
        finish_store("V2.27.write");
        check32(u_dsram_model.mem[32'h5A00>>2],32'h4433_2211,"V2.27.store_low_word");
        check32(u_dsram_model.mem[(32'h5A00>>2)+1],32'h8877_6655,"V2.27.store_high_word");
        check1(mem_arvalid,1'b1,"V2.27.read_still_pending");
        dsram_arready_enable=1'b1;
        finish_bias_read("V2.27.read");
        finish_test("V2.27");
    endtask

    // ------------------------------------------------------------
    // V2.28 Write address stalled while Read completes
    // ------------------------------------------------------------
    task automatic run_v2_28_write_stalled_read_running;
        $display("[TEST][V2.28] Write Stalled, Read Running");
        reset_v2_environment();
        dsram_awready_enable=1'b0;
        prep_store(1,1,8'hFF,32'h5C00,1'b0);
        force dut.output_store_start=1'b1;
        @(negedge clk);
        release dut.output_store_start;
        wait_for_aw(100,"V2.28.write");
        repeat(3) begin
            @(negedge clk);
            check1(mem_awvalid,1'b1,"V2.28.AWVALID_stalled");
            check32(mem_awaddr,32'h5C00,"V2.28.AWADDR_stable");
        end
        start_bias_read(8'hFF,32'h5B00,"V2.28.read");
        finish_bias_read("V2.28.read");
        check1(mem_awvalid,1'b1,"V2.28.write_still_pending");
        dsram_awready_enable=1'b1;
        wait_w_handshakes(2,300,"V2.28.write");
        finish_store("V2.28.write");
        check32(u_dsram_model.mem[32'h5C00>>2],32'h4433_2211,"V2.28.store_low_word");
        check32(u_dsram_model.mem[(32'h5C00>>2)+1],32'h8877_6655,"V2.28.store_high_word");
        finish_test("V2.28");
    endtask

    // ------------------------------------------------------------
    // V2.29 Random stalls on both independent channels
    // ------------------------------------------------------------
    task automatic run_v2_29_both_channels_random_stall;
        $display("[TEST][V2.29] Both Channels Random Stall");
        reset_v2_environment();
        dsram_random_r_gaps=1'b1;
        dsram_random_w_stalls=1'b1;
        dsram_rvalid_enable=1'b0;
        prep_store(1,1,8'hFF,32'h5E00,1'b0);
        start_bias_read(8'hFF,32'h5D00,"V2.29.read");
        @(posedge clk);
        @(negedge clk);
        launch_store("V2.29.write");
        dsram_rvalid_enable=1'b1;
        wait_rw_handshakes(8,2,1000,"V2.29");
        wait_read_idle(100,"V2.29.read");
        release dut.oc_valid_mask;
        release dut.bias_addr;
        finish_store("V2.29.write");
        check32(u_dsram_model.mem[32'h5E00>>2],32'h4433_2211,"V2.29.store_low_word");
        check32(u_dsram_model.mem[(32'h5E00>>2)+1],32'h8877_6655,"V2.29.store_high_word");
        dsram_random_r_gaps=1'b0;
        dsram_random_w_stalls=1'b0;
        finish_test("V2.29");
    endtask

    // ------------------------------------------------------------
    // V2.30 Held request while busy must not be re-accepted.
    // Hold the level throughout the active burst, then remove it while
    // the final R beat is backpressured, before the worker returns IDLE.
    // ------------------------------------------------------------
    task automatic run_v2_30_no_duplicate_held_request;
        int ar_count;
        bit done_seen;
        $display("[TEST][V2.30] No Duplicate Held Request");
        reset_v2_environment();
        dsram_rvalid_enable=1'b1;
        force dut.oc_valid_mask=8'h04;
        force dut.bias_addr=32'h5F00;
        force dut.bias_load_start=1'b1;
        @(negedge clk);
        wait(dut.u_npu_mem_engine.rd_state_q == 5'd1);
        wait_for_ar(100,"V2.30");
        ar_count=0;
        done_seen=0;
        if (mem_arvalid && mem_arready) ar_count++;
        wait(mem_rvalid && mem_rlast);
        @(negedge clk);
        force dut.u_npu_mem_engine.mem_rready=1'b0;
        repeat(2) begin
            @(negedge clk);
            check1(mem_rvalid,1'b1,"V2.30.final_RVALID_held");
            check1(mem_rlast,1'b1,"V2.30.final_RLAST_held");
        end
        release dut.bias_load_start;
        force dut.u_npu_mem_engine.mem_rready=1'b1;
        release dut.u_npu_mem_engine.mem_rready;
        for (int i=0; i<30; i++) begin
            @(posedge clk);
            if (mem_arvalid && mem_arready) ar_count++;
            if (dut.bias_load_done) done_seen=1;
        end
        wait_read_idle(100,"V2.30");
        check32(ar_count,32'd1,"V2.30.exactly_one_AR");
        check1(done_seen,1'b1,"V2.30.bias_done_seen");
        check1(dut.u_npu_mem_engine.rd_cmd_q == 2'd1,1'b1,"V2.30.bias_owner");
        release dut.oc_valid_mask;
        release dut.bias_addr;
        finish_test("V2.30");
    endtask


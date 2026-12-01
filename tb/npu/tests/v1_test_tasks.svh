// V1 Reset / MMIO / Lifecycle testcases
    task automatic run_v1_1_power_on_reset;
        $display("[TEST][V1.1] Power-on Reset");
        u_reset_driver.assert_reset(TB_RESET_CYCLES);
        check_reset_image("V1.1.reset_asserted");
        u_reset_driver.release_reset();
        repeat (TB_POST_RESET_CYCLES) begin
            @(posedge clk);
            check1(dut.npu_busy, 1'b0, "V1.1.post_reset.busy");
            check1(dut.npu_done, 1'b0, "V1.1.post_reset.done");
            check1(dut.npu_start_ready, 1'b1, "V1.1.post_reset.start_ready");
            check1(dut.mem_arvalid, 1'b0, "V1.1.post_reset.ARVALID");
            check1(dut.mem_awvalid, 1'b0, "V1.1.post_reset.AWVALID");
        end
        finish_test("V1.1");
    endtask

    task automatic run_v1_2_reset_hold;
        $display("[TEST][V1.2] Reset Hold");
        u_reset_driver.assert_reset(32);
        repeat (32) begin
            @(posedge clk);
            check_reset_image("V1.2.reset_hold");
        end
        finish_test("V1.2");
    endtask

    task automatic run_v1_3_reset_release;
        $display("[TEST][V1.3] Reset Release");
        u_reset_driver.assert_reset(TB_RESET_CYCLES);
        check_reset_image("V1.3.asserted");
        u_reset_driver.release_reset();
        repeat (TB_POST_RESET_CYCLES) begin
            @(posedge clk);
            check1(dut.npu_busy, 1'b0, "V1.3.busy");
            check1(dut.npu_done, 1'b0, "V1.3.done");
            check1(dut.npu_start_ready, 1'b1, "V1.3.start_ready");
            check1(dut.start_pulse, 1'b0, "V1.3.no_start_pulse");
            check1(dut.mem_arvalid, 1'b0, "V1.3.no_AR");
            check1(dut.mem_awvalid, 1'b0, "V1.3.no_AW");
        end
        finish_test("V1.3");
    endtask

    task automatic run_v1_4_reset_during_idle;
        $display("[TEST][V1.4] Reset During Idle");
        program_minimal_config(16'd1, 16'd1, 32'h1111_0000, 32'd3);
        repeat (3) @(posedge clk);
        check32(dut.cfg_input_base, 32'h1111_0000, "V1.4.pre_reset_config_present");
        u_reset_driver.assert_reset(4);
        check_reset_image("V1.4.idle_reset");
        check32(dut.run_input_base, 32'd0, "V1.4.run_snapshot_cleared");
        u_reset_driver.release_reset();
        repeat (3) @(posedge clk);
        check_reset_image("V1.4.released_idle");
        finish_test("V1.4");
    endtask
    task automatic run_v1_5_reset_during_load;
        $display("[TEST][V1.5] Reset During Load");

        // Bias Load reset.
        begin_minimal_job(16'd8,16'd8,32'h1000_0000,32'd1);
        check1(dut.bias_load_start,1'b1,"V1.5.bias_load_active");
        for (int n=0; n<100; n++) begin
            if ((dut.u_npu_mem_engine.rd_state_q != 0) &&
                (dut.u_npu_mem_engine.rd_cmd_q == 2'd1)) break;
            @(negedge clk);
        end
        check1((dut.u_npu_mem_engine.rd_state_q != 0) &&
               (dut.u_npu_mem_engine.rd_cmd_q == 2'd1),1'b1,"V1.5.bias_worker_active");
        u_reset_driver.assert_reset(4);
        check_reset_image("V1.5.reset_during_bias_load");
        release_all_stage_done();
        u_reset_driver.release_reset();
        repeat (2) @(posedge clk);

        // Input Load reset.
        begin_minimal_job(16'd8,16'd8,32'h1000_0000,32'd1);
        accept_bias_stage();
        wait_main_state(dut.u_npu_controller.MAIN_PREFILL_INPUT,100,"V1.5 input load");
        check1(dut.input_load_start,1'b1,"V1.5.input_load_active");
        for (int n=0; n<150; n++) begin
            if ((dut.u_npu_mem_engine.rd_state_q != 0) &&
                (dut.u_npu_mem_engine.rd_cmd_q == 2'd2)) break;
            @(negedge clk);
        end
        check1((dut.u_npu_mem_engine.rd_state_q != 0) &&
               (dut.u_npu_mem_engine.rd_cmd_q == 2'd2),1'b1,"V1.5.input_worker_active");
        u_reset_driver.assert_reset(4);
        check_reset_image("V1.5.reset_during_input_load");
        release_all_stage_done();
        u_reset_driver.release_reset();
        repeat (2) @(posedge clk);

        // Weight Load reset.
        begin_minimal_job(16'd8,16'd8,32'h1000_0000,32'd1);
        accept_bias_stage();
        accept_input_stage();
        wait_main_state(dut.u_npu_controller.MAIN_PREFILL_WEIGHT,100,"V1.5 weight load");
        check1(dut.weight_load_start,1'b1,"V1.5.weight_load_active");
        for (int n=0; n<200; n++) begin
            if ((dut.u_npu_mem_engine.rd_state_q != 0) &&
                (dut.u_npu_mem_engine.rd_cmd_q == 2'd3)) break;
            @(negedge clk);
        end
        check1((dut.u_npu_mem_engine.rd_state_q != 0) &&
               (dut.u_npu_mem_engine.rd_cmd_q == 2'd3),1'b1,"V1.5.weight_worker_active");
        u_reset_driver.assert_reset(4);
        check_reset_image("V1.5.reset_during_weight_load");
        release_all_stage_done();
        u_reset_driver.release_reset();
        repeat (3) @(posedge clk);
        check_reset_image("V1.5.recovered_idle");
        finish_test("V1.5");
    endtask

    task automatic run_v1_6_reset_during_compute;
        $display("[TEST][V1.6] Reset During Compute");
        begin_minimal_job(16'd1, 16'd1, 32'h1000_0000, 32'd1);
        accept_bias_stage();
        accept_input_stage();
        accept_weight_stage();
        // Hold the request stream at its input handshake so the Sequencer
        // remains in SEQ_ISSUE while the Controller is in its Compute wait.
        force dut.seq_req_ready = 1'b0;
        force dut.compute_done = 1'b0;
        wait_main_state(4'd6, 100, "V1.6 compute launch");
        wait_main_state(4'd10, 100, "V1.6 compute active");
        check32(dut.u_compute_sequencer.state_q, 32'd1, "V1.6 sequencer_in_SEQ_ISSUE");
        repeat (2) @(posedge clk);
        check1(dut.compute_start, 1'b0, "V1.6 launch pulse completed");
        check1(dut.compute_done, 1'b0, "V1.6 completion held off");
        check1(dut.npu_start_ready, 1'b0, "V1.6 controller still owns active job");
        check1(dut.npu_busy, 1'b1, "V1.6 busy during compute wait");
        u_reset_driver.assert_reset(5);
        check_reset_image("V1.6.reset_during_compute");
        release_all_stage_done();
        release dut.seq_req_ready;
        u_reset_driver.release_reset();
        repeat (3) @(posedge clk);
        check_reset_image("V1.6.recovered_idle");
        finish_test("V1.6");
    endtask

    task automatic run_v1_7_reset_during_postprocess;
        $display("[TEST][V1.7] Reset During Postprocess");
        begin_minimal_job(16'd1, 16'd1, 32'h1000_0000, 32'd1);
        accept_bias_stage();
        accept_input_stage();
        accept_weight_stage();
        force dut.compute_done = 1'b0;
        wait_main_state(4'd10, 100, "V1.7 compute wait");
        force dut.compute_done = 1'b1;
        @(posedge clk);
        #1 force dut.compute_done = 1'b0;
        wait_main_state(4'd11, 100, "V1.7 postprocess active");
        check1(dut.postprocess_start, 1'b1, "V1.7 postprocess_start");
        u_reset_driver.assert_reset(5);
        check_reset_image("V1.7.reset_during_postprocess");
        release_all_stage_done();
        u_reset_driver.release_reset();
        repeat (3) @(posedge clk);
        check_reset_image("V1.7.recovered_idle");
        finish_test("V1.7");
    endtask

    task automatic run_v1_8_reset_during_store;
        $display("[TEST][V1.8] Reset During Store");
        begin_minimal_job(16'd1, 16'd1, 32'h1000_0000, 32'd1);
        accept_bias_stage();
        accept_input_stage();
        accept_weight_stage();
        force dut.compute_done = 1'b0;
        wait_main_state(4'd10, 100, "V1.8 compute wait");
        force dut.compute_done = 1'b1;
        @(posedge clk);
        #1 force dut.compute_done = 1'b0;
        wait_main_state(4'd11, 100, "V1.8 postprocess");
        force dut.postprocess_done = 1'b1;
        @(posedge clk);
        #1 force dut.postprocess_done = 1'b0;
        wait_main_state(4'd14, 100, "V1.8 drain output");
        wait_out_state(2'd2, 100, "V1.8 output store active");
        force dut.output_store_done = 1'b0;
        check1(dut.output_store_start, 1'b0, "V1.8 store start pulse has elapsed");
        check1(dut.npu_busy, 1'b1, "V1.8 busy during store");
        u_reset_driver.assert_reset(5);
        check_reset_image("V1.8.reset_during_store");
        release_all_stage_done();
        u_reset_driver.release_reset();
        repeat (3) @(posedge clk);
        check_reset_image("V1.8.recovered_idle");
        finish_test("V1.8");
    endtask

    // ------------------------------------------------------------
    // V1.9 - V1.14 MMIO family
    // ------------------------------------------------------------

    task automatic run_v1_9_rw_register_basic;
        logic [31:0] value;
        $display("[TEST][V1.9] RW Register Basic");
        mmio_write32(`NPU_REG_MODE,         32'h0000_0003, 4'hF);
        mmio_write32(`NPU_REG_INPUT_BASE,   32'h1234_5678, 4'hF);
        mmio_write32(`NPU_REG_WEIGHT_BASE,  32'h2345_6789, 4'hF);
        mmio_write32(`NPU_REG_BIAS_BASE,    32'h3456_789A, 4'hF);
        mmio_write32(`NPU_REG_OUTPUT_BASE,  32'h4567_89AB, 4'hF);
        mmio_write32(`NPU_REG_INPUT_HW,     32'h000A_0014, 4'hF);
        mmio_write32(`NPU_REG_INPUT_C,      32'h0000_0033, 4'hF);
        mmio_write32(`NPU_REG_OUTPUT_HW,    32'h0005_0007, 4'hF);
        mmio_write32(`NPU_REG_OUTPUT_C,     32'h0000_0011, 4'hF);
        mmio_write32(`NPU_REG_KERNEL,       32'h0000_0305, 4'hF);
        mmio_write32(`NPU_REG_STRIDE,       32'h0000_0201, 4'hF);
        mmio_write32(`NPU_REG_PADDING,      32'h0000_0102, 4'hF);
        mmio_write32(`NPU_REG_P_TILE,       32'h0004_0008, 4'hF);
        mmio_write32(`NPU_REG_REQUANT_MUL,  32'hFFFF_FF81, 4'hF);
        mmio_write32(`NPU_REG_REQUANT_SHIFT,32'h0000_001A, 4'hF);

        check_mmio_read(`NPU_REG_MODE,          32'h0000_0003, "V1.9.MODE");
        check_mmio_read(`NPU_REG_INPUT_BASE,    32'h1234_5678, "V1.9.INPUT_BASE");
        check_mmio_read(`NPU_REG_WEIGHT_BASE,   32'h2345_6789, "V1.9.WEIGHT_BASE");
        check_mmio_read(`NPU_REG_BIAS_BASE,     32'h3456_789A, "V1.9.BIAS_BASE");
        check_mmio_read(`NPU_REG_OUTPUT_BASE,   32'h4567_89AB, "V1.9.OUTPUT_BASE");
        check_mmio_read(`NPU_REG_INPUT_HW,      32'h000A_0014, "V1.9.INPUT_HW");
        check_mmio_read(`NPU_REG_INPUT_C,       32'h0000_0033, "V1.9.INPUT_C");
        check_mmio_read(`NPU_REG_OUTPUT_HW,     32'h0005_0007, "V1.9.OUTPUT_HW");
        check_mmio_read(`NPU_REG_OUTPUT_C,      32'h0000_0011, "V1.9.OUTPUT_C");
        check_mmio_read(`NPU_REG_KERNEL,        32'h0000_0305, "V1.9.KERNEL");
        check_mmio_read(`NPU_REG_STRIDE,        32'h0000_0201, "V1.9.STRIDE");
        check_mmio_read(`NPU_REG_PADDING,       32'h0000_0102, "V1.9.PADDING");
        check_mmio_read(`NPU_REG_P_TILE,        32'h0004_0008, "V1.9.P_TILE");
        check_mmio_read(`NPU_REG_REQUANT_MUL,   32'hFFFF_FF81, "V1.9.REQUANT_MUL");
        check_mmio_read(`NPU_REG_REQUANT_SHIFT, 32'h0000_001A, "V1.9.REQUANT_SHIFT");

        check32(dut.cfg_input_h, 32'd10, "V1.9.decoded_input_h");
        check32(dut.cfg_input_w, 32'd20, "V1.9.decoded_input_w");
        check32(dut.cfg_kernel_h, 32'd3, "V1.9.decoded_kernel_h");
        check32(dut.cfg_kernel_w, 32'd5, "V1.9.decoded_kernel_w");
        check32(dut.cfg_requant_mul, 32'hFFFF_FF81, "V1.9.signed_requant_mul");
        check32(dut.cfg_requant_shift, 32'd26, "V1.9.decoded_requant_shift");
        finish_test("V1.9");
    endtask

    task automatic run_v1_10_partial_wstrb;
        $display("[TEST][V1.10] Partial WSTRB");
        mmio_write32(`NPU_REG_INPUT_BASE, 32'h1122_3344, 4'hF);
        mmio_write32(`NPU_REG_INPUT_BASE, 32'h0000_00AA, 4'h1);
        check_mmio_read(`NPU_REG_INPUT_BASE, 32'h1122_33AA, "V1.10.byte0");
        mmio_write32(`NPU_REG_INPUT_BASE, 32'h0000_BB00, 4'h2);
        check_mmio_read(`NPU_REG_INPUT_BASE, 32'h1122_BBAA, "V1.10.byte1");
        mmio_write32(`NPU_REG_INPUT_BASE, 32'h00CC_0000, 4'h4);
        check_mmio_read(`NPU_REG_INPUT_BASE, 32'h11CC_BBAA, "V1.10.byte2");
        mmio_write32(`NPU_REG_INPUT_BASE, 32'hDD00_0000, 4'h8);
        check_mmio_read(`NPU_REG_INPUT_BASE, 32'hDDCC_BBAA, "V1.10.byte3");
        mmio_write32(`NPU_REG_INPUT_BASE, 32'hFFFF_FFFF, 4'h0);
        check_mmio_read(`NPU_REG_INPUT_BASE, 32'hDDCC_BBAA, "V1.10.zero_strobe_no_change");
        finish_test("V1.10");
    endtask

    task automatic run_v1_11_ro_register_access;
        $display("[TEST][V1.11] RO Register Access");
        check_mmio_read(`NPU_REG_STATUS, 32'h0000_0000, "V1.11.STATUS.initial");
        mmio_write32(`NPU_REG_STATUS, 32'hFFFF_FFFF, 4'hF);
        check_mmio_read(`NPU_REG_STATUS, 32'h0000_0000, "V1.11.STATUS.write_ignored");
        check_mmio_read(`NPU_REG_CTRL, 32'h0000_0000, "V1.11.CTRL.read_zero");
        mmio_write32(`NPU_REG_CTRL, 32'h0000_0000, 4'hF);
        check1(dut.start_pulse, 1'b0, "V1.11.CTRL.zero_does_not_start");
        check1(dut.npu_busy, 1'b0, "V1.11.idle_after_RO_access");
        finish_test("V1.11");
    endtask
    task automatic run_v1_12_reserved_address_access;
        $display("[TEST][V1.12] Reserved Address Access");
        mmio_write32(`NPU_REG_INPUT_BASE,32'hCAFE_BABE,4'hF);
        mmio_write32(`NPU_REG_WEIGHT_BASE,32'h1111_2222,4'hF);
        mmio_write32(`NPU_REG_BIAS_BASE,32'h3333_4444,4'hF);
        mmio_write32(`NPU_REG_OUTPUT_BASE,32'h5555_6666,4'hF);
        mmio_write32(`NPU_REG_REQUANT_MUL,32'hFFFF_FFF9,4'hF);

        mmio_write32(12'h00C,32'hFFFF_FFFF,4'hF);
        mmio_write32(12'h048,32'h1234_5678,4'hF);
        mmio_write32(12'hFFC,32'h8765_4321,4'hF);

        check_mmio_read(12'h00C,32'h0,"V1.12.reserved_00C");
        check_mmio_read(12'h048,32'h0,"V1.12.reserved_048");
        check_mmio_read(12'hFFC,32'h0,"V1.12.reserved_FFC");
        check32(dut.cfg_input_base,32'hCAFE_BABE,"V1.12.input_base_unchanged");
        check32(dut.cfg_weight_base,32'h1111_2222,"V1.12.weight_base_unchanged");
        check32(dut.cfg_bias_base,32'h3333_4444,"V1.12.bias_base_unchanged");
        check32(dut.cfg_output_base,32'h5555_6666,"V1.12.output_base_unchanged");
        check32(dut.cfg_requant_mul,32'hFFFF_FFF9,"V1.12.requant_unchanged");
        check1(dut.start_pulse,1'b0,"V1.12.no_spurious_start");
        check1(dut.npu_busy,1'b0,"V1.12.no_spurious_busy");
        finish_test("V1.12");
    endtask
    task automatic run_v1_13_signed_requant_register;
        $display("[TEST][V1.13] Signed Requant Register");
        mmio_write32(`NPU_REG_REQUANT_MUL,32'hFFFF_FF80,4'hF);
        check_mmio_read(`NPU_REG_REQUANT_MUL,32'hFFFF_FF80,"V1.13.readback_negative_128");
        check32(dut.cfg_requant_mul,32'hFFFF_FF80,"V1.13.cfg_signed_negative_128");

        // START must snapshot the signed bit pattern unchanged into run context.
        program_minimal_config(16'd1,16'd1,32'h1000_0000,32'hFFFF_FF80);
        hold_all_stage_done();
        issue_start();
        check1(dut.start_pulse,1'b1,"V1.13.start_accepted");
        wait_main_state(4'd1,100,"V1.13 signed snapshot");
        check32(dut.run_requant_mul,32'hFFFF_FF80,"V1.13.run_signed_snapshot");
        u_reset_driver.assert_reset(3);
        release_all_stage_done();
        u_reset_driver.release_reset();

        mmio_write32(`NPU_REG_REQUANT_MUL,32'h8000_0000,4'hF);
        check32(dut.cfg_requant_mul,32'h8000_0000,"V1.13.cfg_signed_min_int32");
        mmio_write32(`NPU_REG_REQUANT_MUL,32'h7FFF_FFFF,4'hF);
        check32(dut.cfg_requant_mul,32'h7FFF_FFFF,"V1.13.cfg_signed_max_int32");
        finish_test("V1.13");
    endtask
    task automatic run_v1_14_boundary_field_value;
        $display("[TEST][V1.14] Boundary Field Value");

        // Minimum legal field values.
        mmio_write32(`NPU_REG_KERNEL,32'h0000_0101,4'hF);
        mmio_write32(`NPU_REG_STRIDE,32'h0000_0101,4'hF);
        mmio_write32(`NPU_REG_PADDING,32'h0000_0000,4'hF);
        mmio_write32(`NPU_REG_P_TILE,32'h0001_0001,4'hF);
        check32(dut.cfg_kernel_h,32'd1,"V1.14.kernel_h_min");
        check32(dut.cfg_kernel_w,32'd1,"V1.14.kernel_w_min");
        check32(dut.cfg_stride_h,32'd1,"V1.14.stride_h_min");
        check32(dut.cfg_stride_w,32'd1,"V1.14.stride_w_min");
        check32(dut.cfg_pad_h,32'd0,"V1.14.pad_h_min");
        check32(dut.cfg_pad_w,32'd0,"V1.14.pad_w_min");
        check32(dut.cfg_p_tile_h,32'd1,"V1.14.p_tile_h_min");
        check32(dut.cfg_p_tile_w,32'd1,"V1.14.p_tile_w_min");

        // Maximum values representable by the existing register fields.
        mmio_write32(`NPU_REG_KERNEL,32'h0000_FFFF,4'hF);
        mmio_write32(`NPU_REG_STRIDE,32'h0000_FFFF,4'hF);
        mmio_write32(`NPU_REG_PADDING,32'h0000_FFFF,4'hF);
        mmio_write32(`NPU_REG_P_TILE,32'hFFFF_FFFF,4'hF);
        mmio_write32(`NPU_REG_REQUANT_SHIFT,32'h0000_003F,4'hF);
        check32(dut.cfg_kernel_h,32'hFF,"V1.14.kernel_h_max");
        check32(dut.cfg_kernel_w,32'hFF,"V1.14.kernel_w_max");
        check32(dut.cfg_stride_h,32'hFF,"V1.14.stride_h_max");
        check32(dut.cfg_stride_w,32'hFF,"V1.14.stride_w_max");
        check32(dut.cfg_pad_h,32'hFF,"V1.14.pad_h_max");
        check32(dut.cfg_pad_w,32'hFF,"V1.14.pad_w_max");
        check32(dut.cfg_p_tile_h,32'hFFFF,"V1.14.p_tile_h_max");
        check32(dut.cfg_p_tile_w,32'hFFFF,"V1.14.p_tile_w_max");
        check32(dut.cfg_requant_shift,32'h3F,"V1.14.shift_max_6bit");
        finish_test("V1.14");
    endtask

    // ------------------------------------------------------------
    // V1.15 - V1.22 Lifecycle family
    // ------------------------------------------------------------
    task automatic run_v1_15_single_start;
        $display("[TEST][V1.15] Single START");
        program_minimal_config(16'd1,16'd1,32'h1000_0000,32'd1);
        hold_all_stage_done();
        issue_start();
        check1(dut.start_pulse,1'b1,"V1.15.single_accept_pulse");
        wait_main_state(4'd1,100,"V1.15 accepted");
        repeat (4) begin
            @(posedge clk); #1;
            check1(dut.start_pulse,1'b0,"V1.15.no_duplicate_start_pulse");
        end
        check1(dut.npu_busy,1'b1,"V1.15.busy_after_start");
        check32(dut.run_input_base,32'h1000_0000,"V1.15.run_context_latched");
        complete_one_tile_job(1'b0);
        finish_test("V1.15");
    endtask

    task automatic run_v1_16_start_while_busy;
        $display("[TEST][V1.16] START While Busy");
        begin_minimal_job(16'd1, 16'd1, 32'h1000_0000, 32'd7);
        accept_bias_stage();
        wait_main_state(dut.u_npu_controller.MAIN_PREFILL_INPUT, 100, "input_load stage");
        mmio_write32(`NPU_REG_INPUT_BASE, 32'h2000_0000, 4'hF);
        check32(dut.cfg_input_base, 32'h2000_0000, "V1.16.cfg_changed_while_busy");
        issue_start();
        check1(dut.start_pulse, 1'b0, "V1.16.second_start_rejected");

        repeat (4) @(posedge clk);
        check32({28'd0,dut.u_npu_controller.main_state_q}, dut.u_npu_controller.MAIN_PREFILL_INPUT, "V1.16.state_stays_input_load");
        check1(dut.npu_busy, 1'b1, "V1.16.busy_remains_high");
        check32(dut.run_input_base, 32'h1000_0000, "V1.16.no_context_restart");
        u_reset_driver.assert_reset(4);
        check_reset_image("V1.16.cleanup_reset");

        release_all_stage_done();
        finish_test("V1.16");
    endtask

    task automatic run_v1_17_config_write_while_busy;
        $display("[TEST][V1.17] Config Write While Busy");
        begin_minimal_job(16'd1, 16'd1, 32'h1111_0000, 32'd5);
        force dut.bias_load_done = 1'b0;
        mmio_write32(`NPU_REG_INPUT_BASE, 32'h2222_0000, 4'hF);
        mmio_write32(`NPU_REG_REQUANT_MUL, 32'hFFFF_FFF9, 4'hF);
        check32(dut.cfg_input_base, 32'h2222_0000, "V1.17.programming_register_updated");
        check32(dut.run_input_base, 32'h1111_0000, "V1.17.active_input_snapshot_unchanged");
        check32(dut.cfg_requant_mul, 32'hFFFF_FFF9, "V1.17.new_cfg_requant");
        check32(dut.run_requant_mul, 32'd5, "V1.17.active_requant_snapshot_unchanged");
        u_reset_driver.assert_reset(4);
        check_reset_image("V1.17.cleanup_reset");
        release_all_stage_done();
        finish_test("V1.17");
    endtask
    task automatic run_v1_18_done_semantics;
        $display("[TEST][V1.18] DONE Semantics");
        begin_minimal_job(16'd1,16'd1,32'h1000_0000,32'd1);
        complete_one_tile_job(1'b0);
        check1(dut.npu_done,1'b1,"V1.18.done_sticky_after_finish");
        repeat (12) begin
            @(posedge clk); #1;
            check1(dut.npu_done,1'b1,"V1.18.done_remains_high_until_new_start");
            check1(dut.npu_busy,1'b0,"V1.18.busy_low_after_finish");
        end

        // A newly accepted START must clear sticky DONE immediately.
        hold_all_stage_done();
        issue_start();
        check1(dut.start_pulse,1'b1,"V1.18.second_start_accepted");
        wait_main_state(4'd1,100,"V1.18 second run");
        check1(dut.npu_done,1'b0,"V1.18.done_cleared_by_new_start");
        u_reset_driver.assert_reset(3);
        release_all_stage_done();
        u_reset_driver.release_reset();
        finish_test("V1.18");
    endtask
    task automatic run_v1_19_busy_semantics;
        $display("[TEST][V1.19] BUSY Semantics");
        begin_minimal_job(16'd1,16'd1,32'h1000_0000,32'd1);
        check1(dut.npu_busy,1'b1,"V1.19.busy_immediately_after_accept");
        complete_one_tile_job(1'b1);
        check1(dut.npu_busy,1'b0,"V1.19.busy_low_only_after_drain");
        check1(dut.npu_start_ready,1'b1,"V1.19.start_ready_only_after_completion");
        finish_test("V1.19");
    endtask

    task automatic run_v1_20_back_to_back_same_config;
        $display("[TEST][V1.20] Back-to-back Run Same Config");

        begin_minimal_job(16'd1, 16'd1, 32'h1000_0000, 32'd3);
        check_new_job_clean_state(32'h1000_0000, 32'd3, "V1.20.run1_start");
        complete_one_tile_job(1'b0);
        check1(dut.npu_done, 1'b1, "V1.20.run1_done_sticky");
        check_job_recycled_idle("V1.20.after_run1");

        // No reset and no reprogramming: accept the same configuration again.
        hold_all_stage_done();
        issue_start();
        wait_main_state(4'd1, 100, "V1.20.second run accepted");
        check_new_job_clean_state(32'h1000_0000, 32'd3, "V1.20.run2_start");
        complete_one_tile_job(1'b0);
        check1(dut.npu_done, 1'b1, "V1.20.run2_done_sticky");
        check_job_recycled_idle("V1.20.after_run2");

        finish_test("V1.20");
    endtask

    task automatic run_v1_21_back_to_back_different_config;
        $display("[TEST][V1.21] Back-to-back Run Different Config");

        begin_minimal_job(16'd1, 16'd1, 32'h1000_0000, 32'd3);
        check_new_job_clean_state(32'h1000_0000, 32'd3, "V1.21.run1_start");
        complete_one_tile_job(1'b0);
        check_job_recycled_idle("V1.21.after_run1");

        // Deliberately poison all software-visible run parameters for run2.
        // Any stale snapshot from run1 must therefore be observable.
        program_minimal_config(16'd2, 16'd2, 32'h5000_0000, 32'hFFFF_FFFB);
        hold_all_stage_done();
        issue_start();
        wait_main_state(4'd1, 100, "V1.21.second run accepted");
        check_new_job_clean_state(32'h5000_0000, 32'hFFFF_FFFB, "V1.21.run2_start");
        check32(dut.run_input_c, 32'd2, "V1.21.new_input_channels_latched");
        check32(dut.run_output_c, 32'd2, "V1.21.new_output_channels_latched");
        complete_one_tile_job(1'b0);
        check_job_recycled_idle("V1.21.after_run2");

        finish_test("V1.21");
    endtask

    task automatic run_v1_22_repeated_runs;
        logic [31:0] expected_base;
        logic [31:0] expected_mul;

        $display("[TEST][V1.22] Repeated Runs x5");
        for (int run_idx = 0; run_idx < 5; run_idx++) begin
            expected_base = 32'h6000_0000 + (run_idx * 32'h1000);
            expected_mul = 32'd1 + run_idx;

            program_minimal_config(16'd1, 16'd1, expected_base, expected_mul);
            hold_all_stage_done();
            issue_start();
            wait_main_state(4'd1, 100, "V1.22 run accepted");

            check_new_job_clean_state(expected_base, expected_mul,
                                      $sformatf("V1.22.run%0d_start", run_idx));
            complete_one_tile_job(1'b0);
            check1(dut.npu_done, 1'b1,
                   $sformatf("V1.22.run%0d_done_sticky", run_idx));
            check_job_recycled_idle($sformatf("V1.22.run%0d_recycled", run_idx));
        end
        finish_test("V1.22");
    endtask

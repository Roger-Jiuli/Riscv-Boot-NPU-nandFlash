// ------------------------------------------------------------
    // Common helpers
    // ------------------------------------------------------------

    task automatic check32(
        input logic [31:0] actual,
        input logic [31:0] expected,
        input string label
    );
        check_count++;
        if (actual !== expected) begin
            error_count++;
            $error("[CHECK][%s] actual=0x%08h expected=0x%08h", label, actual, expected);
        end
    endtask

    task automatic check1(
        input logic actual,
        input logic expected,
        input string label
    );
        check_count++;
        if (actual !== expected) begin
            error_count++;
            $error("[CHECK][%s] actual=%b expected=%b", label, actual, expected);
        end
    endtask

    task automatic mmio_write32(
        input logic [11:0] addr,
        input logic [31:0] data,
        input logic [3:0] strb
    );
        u_mmio_driver.write32(addr, data, strb, 32);
    endtask

    task automatic mmio_read32(
        input logic [11:0] addr,
        output logic [31:0] data
    );
        u_mmio_driver.read32(addr, data, 32);
    endtask

    task automatic check_mmio_read(
        input logic [11:0] addr,
        input logic [31:0] expected,
        input string label
    );
        logic [31:0] value;
        mmio_read32(addr, value);
        check32(value, expected, label);
    endtask

    task automatic wait_main_state(
        input logic [3:0] target_state,
        input int unsigned timeout_cycles,
        input string label
    );
        bit found;
        found = 1'b0;
        for (int unsigned n = 0; n < timeout_cycles; n++) begin
            if (dut.u_npu_controller.main_state_q === target_state) begin
                found = 1'b1;
                break;
            end
            @(negedge clk);
        end
        if (!found)
            $fatal(1, "[TIMEOUT][%s] waiting MAIN state=%0d, actual=%0d",
                   label, target_state, dut.u_npu_controller.main_state_q);
    endtask

    task automatic wait_out_state(
        input logic [1:0] target_state,
        input int unsigned timeout_cycles,
        input string label
    );
        bit found;
        found = 1'b0;
        for (int unsigned n = 0; n < timeout_cycles; n++) begin
            if (dut.u_npu_controller.out_state_q === target_state) begin
                found = 1'b1;
                break;
            end
            @(negedge clk);
        end
        if (!found)
            $fatal(1, "[TIMEOUT][%s] waiting OUT state=%0d, actual=%0d",
                   label, target_state, dut.u_npu_controller.out_state_q);
    endtask

    task automatic program_minimal_config(
        input logic [15:0] input_channels,
        input logic [15:0] output_channels,
        input logic [31:0] input_base,
        input logic [31:0] requant_mul
    );
        mmio_write32(`NPU_REG_MODE,       32'h0000_0000, 4'hF);
        mmio_write32(`NPU_REG_INPUT_BASE, input_base,     4'hF);
        mmio_write32(`NPU_REG_WEIGHT_BASE,32'h0000_2000, 4'hF);
        mmio_write32(`NPU_REG_BIAS_BASE,  32'h0000_3000, 4'hF);
        mmio_write32(`NPU_REG_OUTPUT_BASE,32'h0000_4000, 4'hF);
        mmio_write32(`NPU_REG_INPUT_HW,   32'h0001_0001, 4'hF);
        mmio_write32(`NPU_REG_INPUT_C,    {16'd0,input_channels}, 4'hF);
        mmio_write32(`NPU_REG_OUTPUT_HW,  32'h0001_0001, 4'hF);
        mmio_write32(`NPU_REG_OUTPUT_C,   {16'd0,output_channels}, 4'hF);
        mmio_write32(`NPU_REG_KERNEL,     32'h0000_0101, 4'hF);
        mmio_write32(`NPU_REG_STRIDE,     32'h0000_0101, 4'hF);
        mmio_write32(`NPU_REG_PADDING,    32'h0000_0000, 4'hF);
        mmio_write32(`NPU_REG_P_TILE,     32'h0001_0001, 4'hF);
        mmio_write32(`NPU_REG_REQUANT_MUL,requant_mul,   4'hF);
        mmio_write32(`NPU_REG_REQUANT_SHIFT,32'd0,       4'hF);
    endtask

    task automatic issue_start;
        mmio_write32(`NPU_REG_CTRL, 32'h0000_0001, 4'h1);
    endtask

    // Shared functional checker for one 64-bit OBUF entry stored through
    // the real 32-bit write interface. It verifies low/high beat ordering,
    // byte strobes and the final DSRAM memory effect.
    task check_one_entry_store(
        input logic [7:0] valid_mask,
        input logic [31:0] base_addr,
        input logic bank,
        input string label
    );
        integer beat_count;
        logic [31:0] beat0_data;
        logic [31:0] beat1_data;
        logic [3:0] beat0_strb;
        logic [3:0] beat1_strb;
        logic [7:0] got_byte;
        logic [7:0] expected_byte;
        integer word_i;
        integer byte_i;
        integer lane_i;

        if (bank)
            dut.u_output_buffer.g_obuf_bank[1].u_data_sram.mem[0] = 64'h8877_6655_4433_2211;
        else
            dut.u_output_buffer.g_obuf_bank[0].u_data_sram.mem[0] = 64'h8877_6655_4433_2211;

        u_dsram_model.mem[base_addr >> 2] = 32'hA5A5_A5A5;
        u_dsram_model.mem[(base_addr >> 2)+1] = 32'h5A5A_5A5A;

        // Build a legal minimal Store context.  The helper directly tests the
        // Store worker, but must still satisfy the DUT/controller ownership and
        // geometry invariants checked by assertions.
        force dut.run_output_base = base_addr;
        force dut.run_output_h = 16'd1;
        force dut.run_output_w = 16'd1;
        force dut.u_npu_controller.obuf_busy_q = bank ? 2'b10 : 2'b01;
        force dut.u_npu_controller.store_bank_q = bank;
        force dut.npu_busy = 1'b1;
        force dut.npu_start_ready = 1'b0;
        force dut.output_store_bank = bank;
        force dut.output_store_oc_base = 16'd0;
        force dut.output_store_p_tile_oh = 16'd0;
        force dut.output_store_p_tile_ow = 16'd0;
        force dut.output_store_p_tile_h = 16'd1;
        force dut.output_store_p_tile_w = 16'd1;
        force dut.output_store_oc_valid_mask = valid_mask;
        force dut.store_output_addr = base_addr;

        beat_count = 0;
        beat0_data = '0;
        beat1_data = '0;
        beat0_strb = '0;
        beat1_strb = '0;

        // Drive synchronous START from a known negedge and keep it asserted
        // across exactly one sampling posedge. Do not depend on the caller's
        // current clock phase (the V2.26 bug class). Force it back low before
        // release so ModelSim's procedural-variable release behavior cannot
        // leave a stale high request behind.
        @(negedge clk);
        force dut.output_store_start = 1'b1;
        @(posedge clk); #1;
        force dut.output_store_start = 1'b0;
        release dut.output_store_start;
        for (int timeout_i=0; timeout_i<300; timeout_i++) begin
            @(posedge clk);
            if (mem_wvalid && mem_wready) begin
                if (beat_count == 0) begin
                    beat0_data = mem_wdata;
                    beat0_strb = mem_wstrb;
                    check1(mem_wlast, 1'b0, {label, ".beat0_not_last"});
                end else if (beat_count == 1) begin
                    beat1_data = mem_wdata;
                    beat1_strb = mem_wstrb;
                    check1(mem_wlast, 1'b1, {label, ".beat1_last"});
                end
                beat_count++;
            end
            if ((beat_count == 2) && (dut.u_npu_mem_engine.wr_state_q == 0))
                break;
        end

        check32(beat_count, 32'd2, {label, ".exactly_two_beats"});
        check32(beat0_data, 32'h4433_2211, {label, ".low32_first"});
        check32(beat1_data, 32'h8877_6655, {label, ".high32_second"});
        check32({28'd0,beat0_strb}, {28'd0,valid_mask[3:0]}, {label, ".low_wstrb"});
        check32({28'd0,beat1_strb}, {28'd0,valid_mask[7:4]}, {label, ".high_wstrb"});

        // Check memory effect byte-by-byte so disabled bytes must retain the
        // preloaded sentinel value rather than being silently overwritten.
        for (lane_i=0; lane_i<8; lane_i=lane_i+1) begin
            word_i = (base_addr >> 2) + (lane_i >> 2);
            byte_i = lane_i & 3;
            got_byte = (u_dsram_model.mem[word_i] >> (byte_i*8)) & 8'hFF;
            if (valid_mask[lane_i])
                expected_byte = (64'h8877_6655_4433_2211 >> (lane_i*8)) & 8'hFF;
            else if (lane_i < 4)
                expected_byte = (32'hA5A5_A5A5 >> (byte_i*8)) & 8'hFF;
            else
                expected_byte = (32'h5A5A_5A5A >> (byte_i*8)) & 8'hFF;
            check32({24'd0,got_byte}, {24'd0,expected_byte},
                    $sformatf("%s.mem_byte%0d",label,lane_i));
        end

        release dut.output_store_bank;
        release dut.output_store_oc_base;
        release dut.run_output_base;
        release dut.run_output_h;
        release dut.run_output_w;

        // ModelSim 18.1 may leave a procedurally-driven variable at its forced
        // value until its original driver executes again. Restore the normal
        // idle image before release, exactly as done for other force/release
        // workarounds in this TB, so this helper cannot leak ownership/BUSY.
        force dut.u_npu_controller.obuf_busy_q = 2'b00;
        force dut.u_npu_controller.store_bank_q = 1'b0;
        force dut.npu_busy = 1'b0;
        force dut.npu_start_ready = 1'b1;
        #1;
        release dut.u_npu_controller.obuf_busy_q;
        release dut.u_npu_controller.store_bank_q;
        release dut.npu_busy;
        release dut.npu_start_ready;
        release dut.output_store_p_tile_oh;
        release dut.output_store_p_tile_ow;
        release dut.output_store_p_tile_h;
        release dut.output_store_p_tile_w;
        release dut.output_store_oc_valid_mask;
        release dut.store_output_addr;
    endtask


    // ------------------------------------------------------------
    // V6.39-V6.42: Direct Store Worker verification.
    // Exercise real OBUF sync reads, memory write FSM, AW/W handshakes and
    // DSRAM byte effect. NO Input Load, PE Compute, or convolution Golden.
    // All expected AW addresses and 64-bit OBUF payloads are TB-owned.
    // ------------------------------------------------------------
    task check_store_tile_directed(
        input integer output_h,
        input integer output_w,
        input integer tile_oh,
        input integer tile_ow,
        input integer tile_h,
        input integer tile_w,
        input integer oc_base,
        input logic bank,
        input logic [7:0] oc_mask,
        input logic [31:0] base_addr,
        input string label
    );
        logic [63:0] expected_entry [0:31];
        integer entry_idx;
        integer lane_idx;
        integer row_idx;
        integer beat_idx;
        integer addr_idx;
        integer word_idx;
        integer byte_idx;
        integer expected_addr;
        integer expected_beat;
        integer n_aw, n_w;
        integer timeout_i;
        integer expected_byte;
        integer got_byte;
        logic [31:0] expected_wdata;
        logic [3:0] expected_wstrb;
        logic [63:0] seed_word;
        bit store_idle_seen;
        begin
            if (tile_h*tile_w < 1 || tile_h*tile_w > 32)
                $fatal(1,"[%s] invalid tile size %0dx%0d",label,tile_h,tile_w);
            if ((tile_oh+tile_h > output_h) ||
                (tile_ow+tile_w > output_w))
                $fatal(1,"[%s] tile outside output geometry",label);

            // Seed DUT OBUF (upstream of the tested Store Worker). The data
            // oracle is generated independently; never read DUT data back to
            // formulate the WDATA expectation.
            for (entry_idx=0; entry_idx<tile_h*tile_w; entry_idx++) begin
                seed_word = 64'd0;
                for (lane_idx=0; lane_idx<8; lane_idx++)
                    seed_word[lane_idx*8 +: 8] =
                        (8'h21 + (entry_idx*8) + lane_idx + oc_base) & 8'hFF;
                expected_entry[entry_idx] = seed_word;
                if (bank)
                    dut.u_output_buffer.g_obuf_bank[1].u_data_sram.mem[entry_idx] = seed_word;
                else
                    dut.u_output_buffer.g_obuf_bank[0].u_data_sram.mem[entry_idx] = seed_word;
            end

            // Initialize target output bytes to a sentinel to detect missing
            // writes and masked-byte clobber, including non-zero tile offsets.
            for (row_idx=0; row_idx<tile_h; row_idx++)
                for (entry_idx=0; entry_idx<tile_w; entry_idx++)
                    for (lane_idx=0; lane_idx<8; lane_idx++) begin
                        addr_idx = base_addr +
                            (((oc_base/8*output_h + tile_oh + row_idx)*output_w
                                + tile_ow + entry_idx)*8) + lane_idx;
                        tb_mem_write_byte(addr_idx, 8'hA5);
                    end

            force dut.run_output_base = base_addr;
            force dut.run_output_h = output_h;
            force dut.run_output_w = output_w;
            force dut.u_npu_controller.obuf_busy_q = bank ? 2'b10 : 2'b01;
            force dut.u_npu_controller.store_bank_q = bank;
            force dut.npu_busy = 1'b1;
            force dut.npu_start_ready = 1'b0;
            force dut.output_store_bank = bank;
            force dut.output_store_oc_base = oc_base;
            force dut.output_store_p_tile_oh = tile_oh;
            force dut.output_store_p_tile_ow = tile_ow;
            force dut.output_store_p_tile_h = tile_h;
            force dut.output_store_p_tile_w = tile_w;
            force dut.output_store_oc_valid_mask = oc_mask;

            n_aw = 0;
            n_w = 0;
            store_idle_seen = 1'b0;
            @(negedge clk);
            force dut.output_store_start = 1'b1;
            @(posedge clk); #1;
            force dut.output_store_start = 1'b0;
            release dut.output_store_start;

            for (timeout_i=0; timeout_i<1500; timeout_i++) begin
                @(posedge clk);
                if (mem_awvalid && mem_awready) begin
                    expected_addr = base_addr +
                        (((oc_base/8*output_h + tile_oh + n_aw)*output_w
                            + tile_ow)*8);
                    check32(mem_awaddr,expected_addr,
                        $sformatf("%s.row%0d.AWADDR",label,n_aw));
                    check32({16'd0,mem_awlen},tile_w*2,
                        $sformatf("%s.row%0d.AWLEN",label,n_aw));
                    n_aw++;
                end
                if (mem_wvalid && mem_wready) begin
                    row_idx = n_w / (2*tile_w);
                    beat_idx = n_w % (2*tile_w);
                    entry_idx = row_idx*tile_w + beat_idx/2;
                    if (entry_idx >= tile_h*tile_w) begin
                        check1(1'b0,1'b1,{label,".unexpected_W_beat"});
                    end else begin
                        expected_beat = beat_idx & 1;
                        if (expected_beat == 0) begin
                            expected_wdata = expected_entry[entry_idx][31:0];
                            expected_wstrb = oc_mask[3:0];
                        end else begin
                            expected_wdata = expected_entry[entry_idx][63:32];
                            expected_wstrb = oc_mask[7:4];
                        end
                        check32(mem_wdata,expected_wdata,
                            $sformatf("%s.entry%0d.half%0d.WDATA",label,
                                      entry_idx,expected_beat));
                        check32({28'd0,mem_wstrb},{28'd0,expected_wstrb},
                            $sformatf("%s.entry%0d.half%0d.WSTRB",label,
                                      entry_idx,expected_beat));
                        check1(mem_wlast,(beat_idx == 2*tile_w-1),
                            $sformatf("%s.row%0d.beat%0d.WLAST",label,
                                      row_idx,beat_idx));
                    end
                    n_w++;
                end
                if ((n_aw == tile_h) &&
                    (n_w == tile_h*tile_w*2) &&
                    (dut.u_npu_mem_engine.wr_state_q == 0)) begin
                    store_idle_seen = 1'b1;
                    break;
                end
            end
            check1(store_idle_seen,1'b1,{label,".store_completed"});
            check32(n_aw,tile_h,{label,".exact_row_bursts"});
            check32(n_w,tile_h*tile_w*2,{label,".exact_W_beats"});

            // Read the memory model only AFTER the last accepted W beat.
            // Disabled bytes must retain 0xA5; enabled bytes must match the
            // independent OBUF payload pattern.
            @(negedge clk);
            for (row_idx=0; row_idx<tile_h; row_idx++)
                for (entry_idx=0; entry_idx<tile_w; entry_idx++)
                    for (lane_idx=0; lane_idx<8; lane_idx++) begin
                        addr_idx = base_addr +
                            (((oc_base/8*output_h + tile_oh + row_idx)*output_w
                                + tile_ow + entry_idx)*8) + lane_idx;
                        word_idx = addr_idx >> 2;
                        byte_idx = addr_idx & 3;
                        got_byte = (u_dsram_model.mem[word_idx] >> (byte_idx*8)) & 8'hFF;
                        expected_byte = oc_mask[lane_idx] ?
                            ((expected_entry[row_idx*tile_w+entry_idx] >>
                              (lane_idx*8)) & 8'hFF) : 8'hA5;
                        check32(got_byte,expected_byte,
                            $sformatf("%s.row%0d.col%0d.oc%0d.mem",
                                      label,row_idx,entry_idx,lane_idx));
                    end

            release dut.output_store_bank;
            release dut.output_store_oc_base;
            release dut.run_output_base;
            release dut.run_output_h;
            release dut.run_output_w;
            force dut.u_npu_controller.obuf_busy_q = 2'b00;
            force dut.u_npu_controller.store_bank_q = 1'b0;
            force dut.npu_busy = 1'b0;
            force dut.npu_start_ready = 1'b1;
            #1;
            release dut.u_npu_controller.obuf_busy_q;
            release dut.u_npu_controller.store_bank_q;
            release dut.npu_busy;
            release dut.npu_start_ready;
            release dut.output_store_p_tile_oh;
            release dut.output_store_p_tile_ow;
            release dut.output_store_p_tile_h;
            release dut.output_store_p_tile_w;
            release dut.output_store_oc_valid_mask;
        end
    endtask

    // Keep worker completion inputs deterministic. The DSRAM model may
    // complete a tiny transaction quickly; these forces let each lifecycle
    // test choose the exact completion edge without altering the DUT RTL.
    task automatic hold_all_stage_done;
        force dut.bias_load_done = 1'b0;
        force dut.input_load_done = 1'b0;
        force dut.weight_load_done = 1'b0;
        force dut.compute_done = 1'b0;
        force dut.postprocess_done = 1'b0;
        force dut.output_store_done = 1'b0;
    endtask

    task automatic release_all_stage_done;
        release dut.bias_load_done;
        release dut.input_load_done;
        release dut.weight_load_done;
        release dut.compute_done;
        release dut.postprocess_done;
        release dut.output_store_done;
    endtask

    task automatic accept_bias_stage;
        wait_main_state(4'd1, 100, "bias stage");
        force dut.bias_load_done = 1'b1;
        @(posedge clk);
        #1 force dut.bias_load_done = 1'b0;
    endtask

    task automatic accept_input_stage;
        wait_main_state(4'd4, 100, "input prefill stage");
        force dut.input_load_done = 1'b1;
        @(posedge clk);
        #1 force dut.input_load_done = 1'b0;
    endtask

    task automatic accept_weight_stage;
        wait_main_state(4'd5, 100, "weight prefill stage");
        force dut.weight_load_done = 1'b1;
        @(posedge clk);
        #1 force dut.weight_load_done = 1'b0;
    endtask

    task automatic accept_compute_stage;
        wait_main_state(4'd10, 200, "last compute wait");
        force dut.compute_done = 1'b1;
        @(posedge clk);
        #1 force dut.compute_done = 1'b0;
    endtask

    task automatic accept_postprocess_stage;
        wait_main_state(4'd11, 100, "postprocess stage");
        force dut.postprocess_done = 1'b1;
        @(posedge clk);
        #1 force dut.postprocess_done = 1'b0;
    endtask

    task automatic complete_one_tile_job(input bit check_busy);
        logic [31:0] status_value;

        accept_bias_stage();
        if (check_busy)
            check1(dut.npu_busy, 1'b1, "BUSY after bias/load");

        // MAIN_PSUM_CLEAR is acknowledged combinationally by the Top.
        wait_main_state(4'd4, 100, "prefill input");
        if (check_busy) check1(dut.npu_busy,1'b1,"BUSY during input prefill");
        accept_input_stage();
        wait_main_state(4'd5, 100, "prefill weight");
        if (check_busy) check1(dut.npu_busy,1'b1,"BUSY during weight prefill");
        accept_weight_stage();

        wait_main_state(4'd6, 100, "compute launch");
        if (check_busy)
            check1(dut.npu_busy, 1'b1, "BUSY during compute launch");

        wait_main_state(4'd10, 100, "last compute wait");

        // The RTL clears completion-history flags while MAIN_RUN_LAUNCH is
        // the registered state. By the time MAIN_RUN_LAST_WAIT is observed,
        // both flags must be clear for this newly launched single-CBLOCK job.
        check1(dut.u_npu_controller.compute_done_seen_q, 1'b0,
               "completion_history.compute_done_cleared_at_launch");
        check1(dut.u_npu_controller.prefetch_done_seen_q, 1'b0,
               "completion_history.prefetch_done_cleared_at_launch");

        if (check_busy) check1(dut.npu_busy,1'b1,"BUSY during compute wait");
        accept_compute_stage();

        wait_main_state(4'd11, 100, "postprocess");
        if (check_busy)
            check1(dut.npu_busy, 1'b1, "BUSY during postprocess");
        accept_postprocess_stage();

        wait_main_state(4'd14, 100, "drain output");
        if (check_busy) check1(dut.npu_busy,1'b1,"BUSY during output drain");
        wait_out_state(2'd2, 100, "output store wait");
        if (check_busy)
            check1(dut.npu_busy, 1'b1, "BUSY during output store");

        force dut.output_store_done = 1'b1;
        @(posedge clk);
        #1 release_all_stage_done();

        wait_main_state(4'd15, 100, "MAIN_DONE");
        wait_main_state(4'd0, 100, "MAIN_IDLE after done");
        for (int unsigned n = 0; n < 10; n++) begin
            @(posedge clk);
            if (dut.npu_done !== 1'b1)
                $fatal(1, "[LIFECYCLE] DONE did not remain asserted after completion");
        end

        mmio_read32(`NPU_REG_STATUS, status_value);
        check1(status_value[`NPU_STATUS_BUSY_BIT], 1'b0, "STATUS.BUSY after completion");
        check1(status_value[`NPU_STATUS_DONE_BIT], 1'b1, "STATUS.DONE after completion");
    endtask

    task automatic begin_minimal_job(
        input logic [15:0] input_channels,
        input logic [15:0] output_channels,
        input logic [31:0] input_base,
        input logic [31:0] requant_mul
    );
        program_minimal_config(input_channels, output_channels, input_base, requant_mul);
        hold_all_stage_done();
        issue_start();
        wait_main_state(4'd1, 100, "job accepted / bias load");
    endtask

    // Check that a completed job has fully released control/worker/OBUF state
    // before software starts the next job. This is intentionally separate from
    // reset checking: configuration/run snapshots are allowed to retain values.
    task automatic check_job_recycled_idle(input string label);
        check32({28'd0,dut.u_npu_controller.main_state_q}, 32'd0,
                {label, ".main_idle"});
        check32({30'd0,dut.u_npu_controller.out_state_q}, 32'd0,
                {label, ".out_idle"});
        check1(dut.npu_busy, 1'b0, {label, ".busy_low"});
        check1(dut.npu_start_ready, 1'b1, {label, ".start_ready"});
        check32({30'd0,dut.u_npu_controller.obuf_busy_q}, 32'd0,
                {label, ".obuf_all_free"});
        check32(dut.u_npu_mem_engine.rd_state_q, 32'd0,
                {label, ".read_worker_idle"});
        check32(dut.u_npu_mem_engine.wr_state_q, 32'd0,
                {label, ".write_worker_idle"});
        check32(dut.u_compute_sequencer.state_q, 32'd0,
                {label, ".compute_sequencer_idle"});
        check32(dut.u_requant_unit.state_q, 32'd0,
                {label, ".requant_idle"});
        check1(dut.mem_arvalid, 1'b0, {label, ".arvalid_low"});
        check1(dut.mem_awvalid, 1'b0, {label, ".awvalid_low"});
        check1(dut.mem_wvalid, 1'b0, {label, ".wvalid_low"});
    endtask

    // Check state visible after a newly accepted START.  Completion-history
    // sticky flags are intentionally excluded: RTL clears them on entry to
    // MAIN_RUN_LAUNCH, not at START acceptance / initial bias-load state.
    task automatic check_new_job_clean_state(
        input logic [31:0] expected_input_base,
        input logic [31:0] expected_requant_mul,
        input string label
    );
        check1(dut.npu_busy, 1'b1, {label, ".busy_high"});
        check1(dut.npu_done, 1'b0, {label, ".done_cleared"});
        check1(dut.npu_start_ready, 1'b0, {label, ".start_not_ready"});
        check32(dut.run_input_base, expected_input_base,
                {label, ".run_input_snapshot"});
        check32(dut.run_requant_mul, expected_requant_mul,
                {label, ".run_requant_snapshot"});
        check32(dut.u_npu_controller.current_oc_base, 32'd0,
                {label, ".oc_counter_reinitialized"});
        check32(dut.u_npu_controller.current_p_tile_oh, 32'd0,
                {label, ".ptile_oh_reinitialized"});
        check32(dut.u_npu_controller.current_p_tile_ow, 32'd0,
                {label, ".ptile_ow_reinitialized"});
        check32({30'd0,dut.u_npu_controller.obuf_busy_q}, 32'd0,
                {label, ".obuf_starts_free"});
    endtask


    // Real Bias-load functional checker shared by V3 directed cases.
    // Drives the existing Memory Engine and verifies command address/length,
    // Bias Buffer lane writes, data and tail suppression.
    task check_bias_load_to_buffer(
        input logic [7:0] valid_mask,
        input logic [31:0] start_addr,
        input logic [31:0] data_tag,
        input string label
    );
        integer lane_i;
        integer write_count;
        integer timeout_i;
        logic done_seen;
        logic [7:0] seen_mask;
        begin
            for (lane_i=0; lane_i<8; lane_i=lane_i+1) begin
                if (valid_mask[lane_i])
                    u_dsram_model.mem[(start_addr + lane_i*4) >> 2] = data_tag | lane_i;
            end

            force dut.oc_valid_mask = valid_mask;
            force dut.bias_addr = start_addr;
            force dut.bias_load_start = 1'b1;
            @(negedge clk);
            wait (dut.u_npu_mem_engine.rd_state_q != 0);
            release dut.bias_load_start;

            for (timeout_i=0; timeout_i<100; timeout_i=timeout_i+1) begin
                if (mem_arvalid) break;
                @(negedge clk);
            end
            check1(mem_arvalid,1'b1,{label,".ARVALID"});
            check32(mem_araddr,start_addr,{label,".ARADDR"});
            check32({16'd0,mem_arlen},$countones(valid_mask),{label,".ARLEN"});

            write_count = 0;
            seen_mask = 8'h00;
            done_seen = 1'b0;
            for (timeout_i=0; timeout_i<400; timeout_i=timeout_i+1) begin
                @(posedge clk); #1;
                if (dut.bbuf_we) begin
                    check1(valid_mask[dut.bbuf_waddr],1'b1,
                           $sformatf("%s.valid_lane_write%0d",label,dut.bbuf_waddr));
                    check32(dut.bbuf_wdata,data_tag | dut.bbuf_waddr,
                            $sformatf("%s.lane%0d_data",label,dut.bbuf_waddr));
                    seen_mask[dut.bbuf_waddr] = 1'b1;
                    write_count = write_count + 1;
                end
                if (dut.bias_load_done) done_seen = 1'b1;
                if (done_seen && dut.u_npu_mem_engine.rd_state_q == 0) break;
            end
            check1(done_seen,1'b1,{label,".done_seen"});
            check32(write_count,$countones(valid_mask),{label,".write_count"});
            check32({24'd0,seen_mask},{24'd0,valid_mask},{label,".lane_mask"});
            for (lane_i=0; lane_i<8; lane_i=lane_i+1) begin
                if (valid_mask[lane_i])
                    check32(dut.bias_data[lane_i],data_tag | lane_i,
                            $sformatf("%s.buffer_lane%0d",label,lane_i));
            end

            release dut.oc_valid_mask;
            release dut.bias_addr;
        end
    endtask

    task automatic check_reset_image(input string label);
        check1(dut.npu_busy, 1'b0, {label, ".busy"});
        check1(dut.npu_done, 1'b0, {label, ".done"});
        check1(dut.npu_start_ready, 1'b1, {label, ".start_ready"});
        check32({28'd0,dut.u_npu_controller.main_state_q}, 32'd0, {label, ".main_state=IDLE"});
        check32({30'd0,dut.u_npu_controller.out_state_q}, 32'd0, {label, ".out_state=IDLE"});
        check32({30'd0,dut.u_npu_controller.obuf_busy_q}, 32'd0, {label, ".obuf_busy"});
        check1(dut.u_npu_controller.compute_done_seen_q, 1'b0, {label, ".compute_done_seen"});
        check1(dut.u_npu_controller.prefetch_done_seen_q, 1'b0, {label, ".prefetch_done_seen"});
        check32(dut.u_npu_controller.current_oc_base, 32'd0, {label, ".current_oc_base"});
        check32(dut.u_npu_controller.current_p_tile_oh, 32'd0, {label, ".current_p_tile_oh"});
        check32(dut.u_npu_controller.current_p_tile_ow, 32'd0, {label, ".current_p_tile_ow"});
        check1(dut.u_npu_controller.producer_bank_q, 1'b0, {label, ".producer_bank"});
        check1(dut.u_npu_controller.store_bank_q, 1'b0, {label, ".store_bank"});
        check32(dut.u_npu_mem_engine.rd_state_q, 32'd0, {label, ".read_worker_idle"});
        check32(dut.u_npu_mem_engine.wr_state_q, 32'd0, {label, ".write_worker_idle"});
        check32(dut.u_compute_sequencer.state_q, 32'd0, {label, ".compute_sequencer_idle"});
        check32(dut.u_requant_unit.state_q, 32'd0, {label, ".requant_idle"});
        check1(dut.mem_arvalid, 1'b0, {label, ".ARVALID"});
        check1(dut.mem_awvalid, 1'b0, {label, ".AWVALID"});
        check1(dut.mem_wvalid, 1'b0, {label, ".WVALID"});
        check1(dut.ibuf_we, 1'b0, {label, ".IBUF_WE"});
        check1(dut.wbuf_we, 1'b0, {label, ".WBUF_WE"});
        check1(dut.bbuf_we, 1'b0, {label, ".BBUF_WE"});
        check1(dut.obuf_we, 1'b0, {label, ".OBUF_WE"});
        check1(dut.psum_clear_start, 1'b0, {label, ".PSUM_CLEAR"});
        check32(dut.cfg_input_base, 32'd0, {label, ".cfg_input_base_reset"});
        check32(dut.cfg_weight_base, 32'd0, {label, ".cfg_weight_base_reset"});
        check32(dut.cfg_bias_base, 32'd0, {label, ".cfg_bias_base_reset"});
        check32(dut.cfg_output_base, 32'd0, {label, ".cfg_output_base_reset"});
        check32(dut.run_input_base, 32'd0, {label, ".run_input_base_reset"});
        check32(dut.run_weight_base, 32'd0, {label, ".run_weight_base_reset"});
        check32(dut.run_bias_base, 32'd0, {label, ".run_bias_base_reset"});
        check32(dut.run_output_base, 32'd0, {label, ".run_output_base_reset"});
        check32(dut.run_input_h, 32'd0, {label, ".run_input_h_reset"});
        check32(dut.run_input_w, 32'd0, {label, ".run_input_w_reset"});
        check32(dut.run_input_c, 32'd0, {label, ".run_input_c_reset"});
        check32(dut.run_output_h, 32'd0, {label, ".run_output_h_reset"});
        check32(dut.run_output_w, 32'd0, {label, ".run_output_w_reset"});
        check32(dut.run_output_c, 32'd0, {label, ".run_output_c_reset"});
        check32(dut.run_kernel_h, 32'd0, {label, ".run_kernel_h_reset"});
        check32(dut.run_kernel_w, 32'd0, {label, ".run_kernel_w_reset"});
        check32(dut.run_requant_mul, 32'd0, {label, ".run_requant_mul_reset"});
        check32(dut.run_requant_shift, 32'd0, {label, ".run_requant_shift_reset"});
        check32(dut.u_npu_mem_engine.rd_cmd_q, 32'd0, {label, ".read_command_owner_reset"});
        check32(dut.u_npu_mem_engine.input_row_q, 32'd0, {label, ".input_row_counter_reset"});
        check32(dut.u_npu_mem_engine.pad_pos_q, 32'd0, {label, ".padding_counter_reset"});
        check32(dut.u_npu_mem_engine.native_beat_q, 32'd0, {label, ".native_beat_counter_reset"});
        check32(dut.u_npu_mem_engine.weight_beat_q, 32'd0, {label, ".weight_beat_counter_reset"});
        check32(dut.u_npu_mem_engine.bias_beat_q, 32'd0, {label, ".bias_beat_counter_reset"});
        check1(dut.u_npu_mem_engine.pad_half_q, 1'b0, {label, ".padding_half_reset"});
        check32(dut.u_compute_sequencer.p_count_q, 32'd0, {label, ".sequencer_p_count_reset"});
        check32(dut.u_compute_sequencer.p_batch_idx_q, 32'd0, {label, ".sequencer_p_batch_reset"});
        check32(dut.u_compute_sequencer.ic_idx_q, 32'd0, {label, ".sequencer_ic_reset"});
        check32(dut.u_compute_sequencer.kh_idx_q, 32'd0, {label, ".sequencer_kh_reset"});
        check32(dut.u_compute_sequencer.kw_idx_q, 32'd0, {label, ".sequencer_kw_reset"});
        check32(dut.u_requant_unit.p_count_q, 32'd0, {label, ".requant_p_count_reset"});
        check32(dut.u_requant_unit.post_p_idx_q, 32'd0, {label, ".requant_p_index_reset"});
        for (int bank_idx = 0; bank_idx < 8; bank_idx++) begin
            check32(dut.u_npu_mem_engine.ibuf_bank_count_q[bank_idx], 32'd0,
                    $sformatf("%s.ibuf_bank_count[%0d]", label, bank_idx));
        end
        for (int obuf_idx = 0; obuf_idx < 2; obuf_idx++) begin
            check32(dut.u_npu_controller.obuf_oc_base_q[obuf_idx], 32'd0,
                    $sformatf("%s.obuf_oc_base[%0d]", label, obuf_idx));
            check32(dut.u_npu_controller.obuf_oh_q[obuf_idx], 32'd0,
                    $sformatf("%s.obuf_oh[%0d]", label, obuf_idx));
            check32(dut.u_npu_controller.obuf_ow_q[obuf_idx], 32'd0,
                    $sformatf("%s.obuf_ow[%0d]", label, obuf_idx));
            check32(dut.u_npu_controller.obuf_h_q[obuf_idx], 32'd0,
                    $sformatf("%s.obuf_h[%0d]", label, obuf_idx));
            check32(dut.u_npu_controller.obuf_w_q[obuf_idx], 32'd0,
                    $sformatf("%s.obuf_w[%0d]", label, obuf_idx));
            check32(dut.u_npu_controller.obuf_oc_mask_q[obuf_idx], 32'd0,
                    $sformatf("%s.obuf_oc_mask[%0d]", label, obuf_idx));
        end
    endtask

    // ------------------------------------------------------------
    // V1.1 - V1.8 Reset family
    // ------------------------------------------------------------


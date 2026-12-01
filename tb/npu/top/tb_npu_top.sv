`timescale 1ns/1ps
`include "npu_defs.svh"

module tb_npu_top;

    import tb_npu_pkg::*;

    logic clk;
    logic rst_n;

    logic        mmio_read;
    logic        mmio_write;
    logic [11:0] mmio_addr;
    logic [31:0] mmio_wdata;
    logic [3:0]  mmio_wstrb;
    logic [31:0] mmio_rdata;
    logic        mmio_ready;

    logic        dsram_arready_enable;
    logic        dsram_awready_enable;
    logic        dsram_wready_enable;
    logic        dsram_rvalid_enable;
    logic        dsram_random_r_gaps;
    logic        dsram_random_w_stalls;

    logic        mem_arvalid;
    logic        mem_arready;
    logic [31:0] mem_araddr;
    logic [15:0] mem_arlen;
    logic        mem_rvalid;
    logic        mem_rready;
    logic [31:0] mem_rdata;
    logic        mem_rlast;

    logic        mem_awvalid;
    logic        mem_awready;
    logic [31:0] mem_awaddr;
    logic [15:0] mem_awlen;
    logic        mem_wvalid;
    logic        mem_wready;
    logic [31:0] mem_wdata;
    logic [3:0]  mem_wstrb;
    logic        mem_wlast;

    int unsigned check_count;
    int unsigned error_count;
    string selected_test;

    always #(TB_CLK_PERIOD_NS/2) clk = ~clk;

    tb_reset_driver u_reset_driver (
        .clk(clk),
        .rst_n(rst_n)
    );

    tb_mmio_driver u_mmio_driver (
        .clk(clk),
        .mmio_read(mmio_read),
        .mmio_write(mmio_write),
        .mmio_addr(mmio_addr),
        .mmio_wdata(mmio_wdata),
        .mmio_wstrb(mmio_wstrb),
        .mmio_rdata(mmio_rdata),
        .mmio_ready(mmio_ready)
    );

`ifdef TB_LARGE_E2E_MEM
    // Enable for V8.27/V8.28 only, avoiding 8 MiB initialization in normal runs.
    tb_dsram_model #(.MEM_WORDS(2097152)) u_dsram_model (
`else
    tb_dsram_model #(.MEM_WORDS(65536)) u_dsram_model (
`endif
        .clk(clk), .rst_n(rst_n),
        .arready_enable(dsram_arready_enable),
        .awready_enable(dsram_awready_enable),
        .wready_enable(dsram_wready_enable),
        .rvalid_enable(dsram_rvalid_enable),
        .random_r_gaps(dsram_random_r_gaps),
        .random_w_stalls(dsram_random_w_stalls),
        .arvalid(mem_arvalid), .arready(mem_arready),
        .araddr(mem_araddr), .arlen(mem_arlen),
        .rvalid(mem_rvalid), .rready(mem_rready),
        .rdata(mem_rdata), .rlast(mem_rlast),
        .awvalid(mem_awvalid), .awready(mem_awready),
        .awaddr(mem_awaddr), .awlen(mem_awlen),
        .wvalid(mem_wvalid), .wready(mem_wready),
        .wdata(mem_wdata), .wstrb(mem_wstrb), .wlast(mem_wlast)
    );

    tb_protocol_monitor u_protocol_monitor (
        .clk(clk), .rst_n(rst_n),
        .arvalid(mem_arvalid), .arready(mem_arready),
        .araddr(mem_araddr), .arlen(mem_arlen),
        .rvalid(mem_rvalid), .rready(mem_rready),
        .rdata(mem_rdata), .rlast(mem_rlast),
        .awvalid(mem_awvalid), .awready(mem_awready),
        .awaddr(mem_awaddr), .awlen(mem_awlen),
        .wvalid(mem_wvalid), .wready(mem_wready),
        .wdata(mem_wdata), .wstrb(mem_wstrb), .wlast(mem_wlast)
    );

    tb_mmio_monitor u_mmio_monitor (
        .clk(clk), .rst_n(rst_n),
        .mmio_read(mmio_read), .mmio_write(mmio_write),
        .mmio_addr(mmio_addr), .mmio_wdata(mmio_wdata),
        .mmio_wstrb(mmio_wstrb), .mmio_rdata(mmio_rdata),
        .mmio_ready(mmio_ready)
    );

    npu_top dut (
        .clk(clk),
        .rst_n(rst_n),

        .mmio_read(mmio_read),
        .mmio_write(mmio_write),
        .mmio_addr(mmio_addr),
        .mmio_wdata(mmio_wdata),
        .mmio_wstrb(mmio_wstrb),
        .mmio_rdata(mmio_rdata),
        .mmio_ready(mmio_ready),

        .mem_arvalid(mem_arvalid),
        .mem_arready(mem_arready),
        .mem_araddr(mem_araddr),
        .mem_arlen(mem_arlen),
        .mem_rvalid(mem_rvalid),
        .mem_rready(mem_rready),
        .mem_rdata(mem_rdata),
        .mem_rlast(mem_rlast),

        .mem_awvalid(mem_awvalid),
        .mem_awready(mem_awready),
        .mem_awaddr(mem_awaddr),
        .mem_awlen(mem_awlen),
        .mem_wvalid(mem_wvalid),
        .mem_wready(mem_wready),
        .mem_wdata(mem_wdata),
        .mem_wstrb(mem_wstrb),
        .mem_wlast(mem_wlast)
    );

    // Read-only C3 scoreboard probes; generate indices are elaboration-time
    // constants, so no forced RTL state and no variable generate hierarchy.
    wire signed [31:0] e2e_pe_psum_probe [0:3][0:7][0:7];
    generate
        for (genvar b=0;b<4;b++) begin : g_e2e_probe_batch
            for (genvar pp=0;pp<8;pp++) begin : g_e2e_probe_p
                for (genvar oo=0;oo<8;oo++) begin : g_e2e_probe_oc
                    assign e2e_pe_psum_probe[b][pp][oo] =
                        dut.u_pe_array.g_pe_row[pp].g_pe_col[oo].u_pe.psum[b];
                end
            end
        end
    endgenerate

    tb_control_assertions u_control_assertions (
        .clk(clk), .rst_n(rst_n),
        .npu_busy(dut.npu_busy),
        .npu_done(dut.npu_done),
        .npu_start_ready(dut.npu_start_ready),
        .start_pulse(dut.start_pulse),
        .output_store_start(dut.output_store_start),
        .obuf_busy(dut.u_npu_controller.obuf_busy_q)
    );
/*
    task automatic check_true(input logic condition, input string message);
        check_count++;
        if (condition !== 1'b1) begin
            error_count++;
            $error("[CHECK][%s] condition=%b", message, condition);
        end
    endtask

    task automatic check_reset_snapshot(input string phase_name);
        check_true(dut.npu_busy === 1'b0, {phase_name, ".npu_busy"});
        check_true(dut.npu_done === 1'b0, {phase_name, ".npu_done"});
        check_true(dut.npu_start_ready === 1'b1, {phase_name, ".npu_start_ready"});

        check_true(dut.u_npu_controller.main_state_q === 4'd0,
                   {phase_name, ".controller.main_state_q=MAIN_IDLE"});
        check_true(dut.u_npu_controller.out_state_q === 2'd0,
                   {phase_name, ".controller.out_state_q=OUT_IDLE"});
        check_true(dut.u_npu_controller.compute_done_seen_q === 1'b0,
                   {phase_name, ".compute_done_seen_q"});
        check_true(dut.u_npu_controller.prefetch_done_seen_q === 1'b0,
                   {phase_name, ".prefetch_done_seen_q"});
        check_true(dut.u_npu_controller.obuf_busy_q === 2'b00,
                   {phase_name, ".obuf_busy_q"});

        check_true(!$isunknown(dut.u_npu_mem_engine.rd_state_q),
                   {phase_name, ".mem_engine.rd_state_known"});
        check_true(!$isunknown(dut.u_npu_mem_engine.wr_state_q),
                   {phase_name, ".mem_engine.wr_state_known"});
        check_true(!$isunknown(dut.u_compute_sequencer.state_q),
                   {phase_name, ".compute_sequencer.state_known"});
        check_true(!$isunknown(dut.u_requant_unit.state_q),
                   {phase_name, ".requant_unit.state_known"});

        check_true(mem_arvalid === 1'b0, {phase_name, ".mem_arvalid"});
        check_true(mem_awvalid === 1'b0, {phase_name, ".mem_awvalid"});
        check_true(mem_wvalid  === 1'b0, {phase_name, ".mem_wvalid"});
        check_true(dut.psum_clear_start === 1'b0, {phase_name, ".psum_clear_start"});
        check_true(dut.ibuf_we === 1'b0, {phase_name, ".ibuf_we"});
        check_true(dut.wbuf_we === 1'b0, {phase_name, ".wbuf_we"});
        check_true(dut.bbuf_we === 1'b0, {phase_name, ".bbuf_we"});
        check_true(dut.obuf_we === 1'b0, {phase_name, ".obuf_we"});
    endtask
*/
    task automatic finish_test(input string test_id);
        $display("[TEST][%s] checks=%0d errors=%0d", test_id, check_count, error_count);
        if (error_count != 0)
            $fatal(1, "[TEST][%s] FAIL", test_id);
        $display("[TEST][%s] PASS", test_id);
    endtask

    // Common TB utilities must be visible before testcase files.
    `include "common/tb_test_utils.svh"
    `include "common/tb_data_utils.svh"
    `include "common/tb_e2e_utils.svh"

    // Test plan files map 1:1 to V1...V8.
    `include "tests/v1_test_tasks.svh"
    `include "tests/v2_test_tasks.svh"
    `include "tests/v3_test_tasks.svh"
    `include "tests/v4_test_tasks.svh"
    `include "tests/v5_test_tasks.svh"
    `include "tests/v6_test_tasks.svh"
    `include "tests/v7_test_tasks.svh"
    `include "tests/v8_test_tasks.svh"


    initial begin
        clk = 1'b0;
        dsram_arready_enable = 1'b1;
        dsram_awready_enable = 1'b1;
        dsram_wready_enable = 1'b1;
        dsram_rvalid_enable = 1'b1;
        dsram_random_r_gaps = 1'b0;
        dsram_random_w_stalls = 1'b0;
        check_count = 0;
        error_count = 0;
        selected_test = "V1.1";

        if ($value$plusargs("TEST_ID=%s", selected_test))
            $display("[TB] TEST_ID override: %s", selected_test);
        else
            $display("[TB] TEST_ID default: %s", selected_test);

        #1;
        
        if ((selected_test != "V1.1") &&
            (selected_test != "V1.2") &&
            (selected_test != "V1.3")) begin
                u_reset_driver.reset_dut(TB_RESET_CYCLES, TB_POST_RESET_CYCLES);
        end
        
        #1;

        case (selected_test)
            "V1.1":  run_v1_1_power_on_reset();
            "V1.2":  run_v1_2_reset_hold();
            "V1.3":  run_v1_3_reset_release();
            "V1.4":  run_v1_4_reset_during_idle();
            "V1.5":  run_v1_5_reset_during_load();
            "V1.6":  run_v1_6_reset_during_compute();
            "V1.7":  run_v1_7_reset_during_postprocess();
            "V1.8":  run_v1_8_reset_during_store();
            "V1.9":  run_v1_9_rw_register_basic();
            "V1.10": run_v1_10_partial_wstrb();
            "V1.11": run_v1_11_ro_register_access();
            "V1.12": run_v1_12_reserved_address_access();
            "V1.13": run_v1_13_signed_requant_register();
            "V1.14": run_v1_14_boundary_field_value();
            "V1.15": run_v1_15_single_start();
            "V1.16": run_v1_16_start_while_busy();
            "V1.17": run_v1_17_config_write_while_busy();
            "V1.18": run_v1_18_done_semantics();
            "V1.19": run_v1_19_busy_semantics();
            "V1.20": run_v1_20_back_to_back_same_config();
            "V1.21": run_v1_21_back_to_back_different_config();
            "V1.22": run_v1_22_repeated_runs();
            "V2.1": run_v2_1_ar_immediate_accept();
            "V2.2": run_v2_2_ar_stall_one();
            "V2.3": run_v2_3_ar_stall_long();
            "V2.4": run_v2_4_consecutive_read_transactions();
            "V2.5": run_v2_5_ar_payload_stability();
            "V2.6": run_v2_6_continuous_rvalid();
            "V2.7": run_v2_7_random_rvalid_gaps();
            "V2.8": run_v2_8_single_beat_read();
            "V2.9": run_v2_9_multi_beat_read();
            "V2.10": run_v2_10_rlast_exact_final();
            "V2.11": run_v2_11_read_data_hold();
            "V2.12": run_v2_12_read_burst_boundary();
            "V2.13": run_v2_13_aw_immediate_accept();
            "V2.14": run_v2_14_aw_stall();
            "V2.15": run_v2_15_long_aw_stall();
            "V2.16": run_v2_16_consecutive_aw();
            "V2.17": run_v2_17_wready_always_high();
            "V2.18": run_v2_18_wready_random_stall();
            "V2.19": run_v2_19_wlast_exact_final();
            "V2.20": run_v2_20_wstrb_functional();
            "V2.21": run_v2_21_low_high_ordering();
            "V2.22": run_v2_22_row_to_row_store();
            "V2.23": run_v2_23_bias_to_input_handoff();
            "V2.24": run_v2_24_input_to_weight_handoff();
            "V2.25": run_v2_25_weight_to_input_handoff();
            "V2.26": run_v2_26_read_write_concurrent();
            "V2.27": run_v2_27_read_stalled_write_running();
            "V2.28": run_v2_28_write_stalled_read_running();
            "V2.29": run_v2_29_both_channels_random_stall();
            "V2.30": run_v2_30_no_duplicate_held_request();
            "V3.1": run_v3_1_bias_load_8_oc();
            "V3.2": run_v3_2_bias_oc_tail();
            "V3.3": run_v3_3_bias_base_offset();
            "V3.4": run_v3_4_ibuf_single_entry();
            "V3.5": run_v3_5_low_high_half_ordering();
            "V3.6": run_v3_6_ibuf_8_bank_basic_mapping();
            "V3.7": run_v3_7_row_base_metadata();
            "V3.8": run_v3_8_multi_row_input_union();
            "V3.9": run_v3_9_multi_bank_compute_read();
            "V3.10": run_v3_10_p_tail_read();
            "V3.11": run_v3_11_ic_tail_input();
            "V3.12": run_v3_12_padding_top();
            "V3.13": run_v3_13_padding_bottom();
            "V3.14": run_v3_14_padding_left();
            "V3.15": run_v3_15_padding_right();
            "V3.16": run_v3_16_padding_corner();
            "V3.17": run_v3_17_padding_no_dsram_access();
            "V3.18": run_v3_18_rgb888_basic();
            "V3.19": run_v3_19_rgb_high_lanes_zero();
            "V3.20": run_v3_20_rgb_two_half_write();
            "V3.21": run_v3_21_cin_eq_3_native_mode();
            "V3.22": run_v3_22_wbuf_8_oc_banks();
            "V3.23": run_v3_23_kernel_row_col_mapping();
            "V3.24": run_v3_24_ic_lane_mapping();
            "V3.25": run_v3_25_ping_pong_alternation();
            "V3.26": run_v3_26_streaming_slot();
            "V3.27": run_v3_27_residency_slot_mapping();
            "V3.28": run_v3_28_residency_exact_capacity();
            "V3.29": run_v3_29_residency_below_capacity();
            "V3.30": run_v3_30_residency_above_capacity();
            "V3.31": run_v3_31_oc_tail_weight_bank();
            "V3.32": run_v3_32_obuf_single_write();
            "V3.33": run_v3_33_byte_lane_ordering();
            "V3.34": run_v3_34_obuf_32_entries();
            "V3.35": run_v3_35_obuf_sync_read();
            "V3.36": run_v3_36_ping_pong_producer_switch();
            "V3.37": run_v3_37_bank_context_snapshot();
            "V3.38": run_v3_38_producer_consumer_isolation();
            "V4.1": run_v4_1_x();
            "V4.2": run_v4_2_x();
            "V4.3": run_v4_3_x();
            "V4.4": run_v4_4_x();
            "V4.5": run_v4_5_128_x_128();
            "V4.6": run_v4_6_128_x_127();
            "V4.7": run_v4_7_127_x_127();
            "V4.8": run_v4_8_zero_input();
            "V4.9": run_v4_9_zero_weight();
            "V4.10": run_v4_10_single_pe_effective();
            "V4.11": run_v4_11_8_p_x_1_oc();
            "V4.12": run_v4_12_1_p_x_8_oc();
            "V4.13": run_v4_13_full_8x8();
            "V4.14": run_v4_14_input_broadcast();
            "V4.15": run_v4_15_weight_broadcast();
            "V4.16": run_v4_16_psum_clear();
            "V4.17": run_v4_17_1_c_block_accumulate();
            "V4.18": run_v4_18_2_c_block_accumulate();
            "V4.19": run_v4_19_3_c_block_accumulate();
            "V4.20": run_v4_20_max_c_block_count();
            "V4.21": run_v4_21_negative_psum();
            "V4.22": run_v4_22_positive_psum();
            "V4.23": run_v4_23_mixed_sign_psum();
            "V4.24": run_v4_24_near_int32_positive_limit();
            "V4.25": run_v4_25_near_int32_negative_limit();
            "V4.26": run_v4_26_p_eq_1();
            "V4.27": run_v4_27_p_eq_7();
            "V4.28": run_v4_28_p_eq_8();
            "V4.29": run_v4_29_p_eq_9();
            "V4.30": run_v4_30_p_eq_15();
            "V4.31": run_v4_31_p_eq_16();
            "V4.32": run_v4_32_p_eq_17();
            "V4.33": run_v4_33_p_eq_24();
            "V4.34": run_v4_34_p_eq_31();
            "V4.35": run_v4_35_p_eq_32();
            "V4.36": run_v4_36_c0_last_not_done();
            "V4.37": run_v4_37_c1_last_not_done();
            "V4.38": run_v4_38_c2_last_not_done();
            "V4.39": run_v4_39_final_c3_commit_done();
            "V4.40": run_v4_40_pipeline_continuous_valid();
            "V4.41": run_v4_41_pipeline_tail_mask();
            "V5.1": run_v5_1_compute_first();
            "V5.2": run_v5_2_prefetch_first();
            "V5.3": run_v5_3_same_cycle_done();
            "V5.4": run_v5_4_compute_much_earlier();
            "V5.5": run_v5_5_prefetch_much_earlier();
            "V5.6": run_v5_6_input_only_prefetch();
            "V5.7": run_v5_7_input_weight_prefetch();
            "V5.8": run_v5_8_residency_skip_weight();
            "V5.9": run_v5_9_last_c_block_no_prefetch();
            "V5.10": run_v5_10_first_c_block_prefill();
            "V5.11": run_v5_11_prefill_weight_after_input();
            "V5.12": run_v5_12_2_c_block_ping_pong();
            "V5.13": run_v5_13_3_c_block_ping_pong();
            "V5.14": run_v5_14_4_c_block_ping_pong();
            "V5.15": run_v5_15_residency_ping_pong_selection();
            "V5.16": run_v5_16_single_p_tile();
            "V5.17": run_v5_17_two_p_tile();
            "V5.18": run_v5_18_multiple_p_tile();
            "V5.19": run_v5_19_single_oc_tile();
            "V5.20": run_v5_20_multiple_oc_tile();
            "V5.21": run_v5_21_p_tile_x_oc_tile_nested_loop();
            "V5.22": run_v5_22_last_p_tile_tail();
            "V5.23": run_v5_23_last_oc_tile_tail();
            "V5.24": run_v5_24_pp_while_previous_store();
            "V5.25": run_v5_25_compute_while_store();
            "V5.26": run_v5_26_load_compute_store_concurrent();
            "V5.27": run_v5_27_store_slower_than_compute();
            "V5.28": run_v5_28_no_free_obuf();
            "V5.29": run_v5_29_store_bank_context_stable();
            "V6.1": run_v6_1_bias_zero();
            "V6.2": run_v6_2_positive_bias();
            "V6.3": run_v6_3_negative_bias();
            "V6.4": run_v6_4_mul_eq_1_shift_eq_0();
            "V6.5": run_v6_5_mul_eq_0();
            "V6.6": run_v6_6_negative_mul();
            "V6.7": run_v6_7_shift_eq_0();
            "V6.8": run_v6_8_small_shift();
            "V6.9": run_v6_9_large_shift();
            "V6.10": run_v6_10_positive_half();
            "V6.11": run_v6_11_positive_exact_half();
            "V6.12": run_v6_12_positive_half();
            "V6.13": run_v6_13_negative_half();
            "V6.14": run_v6_14_negative_exact_half();
            "V6.15": run_v6_15_negative_half();
            "V6.16": run_v6_16_126();
            "V6.17": run_v6_17_127();
            "V6.18": run_v6_18_128();
            "V6.19": run_v6_19_large_positive();
            "V6.20": run_v6_20_127();
            "V6.21": run_v6_21_128();
            "V6.22": run_v6_22_129();
            "V6.23": run_v6_23_large_negative();
            "V6.24": run_v6_24_p_eq_1_scan();
            "V6.25": run_v6_25_p_eq_8_scan();
            "V6.26": run_v6_26_p_eq_9_scan();
            "V6.27": run_v6_27_p_eq_32_scan();
            "V6.28": run_v6_28_p_idxtobatch_lane_mapping();
            "V6.29": run_v6_29_invalid_oc_zero();
            "V6.30": run_v6_30_final_write_eq_done();
            "V6.31": run_v6_31_cout_tail_eq_1();
            "V6.32": run_v6_32_cout_tail_eq_2();
            "V6.33": run_v6_33_cout_tail_eq_3();
            "V6.34": run_v6_34_cout_tail_eq_4();
            "V6.35": run_v6_35_cout_tail_eq_5();
            "V6.36": run_v6_36_cout_tail_eq_6();
            "V6.37": run_v6_37_cout_tail_eq_7();
            "V6.38": run_v6_38_cout_tail_eq_8();
            "V6.39": run_v6_39_p_tail_no_extra_entry();
            "V6.40": run_v6_40_multi_row_store();
            "V6.41": run_v6_41_multi_p_tile_store_address();
            "V6.42": run_v6_42_multi_oc_tile_store_address();
            "V7.1": run_v7_1_k1_cin_eq_1_cout_eq_1_p_eq_1();
            "V7.2": run_v7_2_k1_cin_eq_8_cout_eq_8_single_p_tile();
            "V7.3": run_v7_3_k1_cin_eq_16_cout_eq_8_multi_c_block();
            "V7.4": run_v7_4_k1_cin_eq_8_cout_eq_16_multi_oc_tile();
            "V7.5": run_v7_5_k1_cin_eq_16_cout_eq_16();
            "V7.6": run_v7_6_cin_eq_7();
            "V7.7": run_v7_7_cin_eq_9();
            "V7.8": run_v7_8_cin_eq_13();
            "V7.9": run_v7_9_cout_eq_5();
            "V7.10": run_v7_10_cout_eq_9();
            "V7.11": run_v7_11_cin_eq_13_cout_eq_5();
            "V7.12": run_v7_12_cin_eq_17_cout_eq_13();
            "V7.13": run_v7_13_p_count_8();
            "V7.14": run_v7_14_p_count_eq_8();
            "V7.15": run_v7_15_p_count_eq_9();
            "V7.16": run_v7_16_p_count_eq_31();
            "V7.17": run_v7_17_p_count_eq_32();
            "V7.18": run_v7_18_two_p_tile();
            "V7.19": run_v7_19_3_p_tile();
            "V7.20": run_v7_20_tiny_last_p_tile();
            "V7.21": run_v7_21_k3_no_padding();
            "V7.22": run_v7_22_k3_pad_eq_1();
            "V7.23": run_v7_23_k3_ic_tail();
            "V7.24": run_v7_24_k3_oc_tail();
            "V7.25": run_v7_25_k3_p_tail();
            "V7.26": run_v7_26_k3_multi_p_tile();
            "V7.27": run_v7_27_k3_multi_c_block_multi_oc_tile();
            "V7.28": run_v7_28_k1_stride2();
            "V7.29": run_v7_29_k3_stride2_no_pad();
            "V7.30": run_v7_30_k3_stride2_pad1();
            "V7.31": run_v7_31_stride2_p_tail();
            "V7.32": run_v7_32_residency_on_2_c_block();
            "V7.33": run_v7_33_residency_on_multi_p_tile();
            "V7.34": run_v7_34_residency_on_multi_oc_tile();
            "V7.35": run_v7_35_residency_exact_capacity();
            "V7.36": run_v7_36_residency_just_over_capacity();
            "V7.37": run_v7_37_streaming_vs_residency_equivalence();
            "V7.38": run_v7_38_rgb888_k1();
            "V7.39": run_v7_39_rgb888_k3_pad1();
            "V7.40": run_v7_40_rgb888_multi_p_tile();
            "V7.41": run_v7_41_rgb888_cout_tail();
            "V7.42": run_v7_42_multi_p_tile_multi_c_block_multi_oc_tile();
            "V7.43": run_v7_43_full_multi_dim_residency();
            "V7.44": run_v7_44_full_multi_dim_ic_oc_tail();
            "V7.45": run_v7_45_full_multi_dim_padding();
            "V7.46": run_v7_46_full_multi_dim_store_overlap();
            "V7.47": run_v7_47_maximum_complexity_directed_case();
            "V8.1": run_v8_1_0_stall_baseline();
            "V8.2": run_v8_2_10_random_stall();
            "V8.3": run_v8_3_25_random_stall();
            "V8.4": run_v8_4_50_random_stall();
            "V8.5": run_v8_5_75_random_stall();
            "V8.6": run_v8_6_long_deterministic_ar_stall();
            "V8.7": run_v8_7_long_deterministic_r_gap();
            "V8.8": run_v8_8_long_deterministic_aw_stall();
            "V8.9": run_v8_9_long_deterministic_w_stall();
            "V8.10": run_v8_10_simultaneous_read_write_severe_stall();
            "V8.11": run_v8_11_100_constrained_random_convs();
            "V8.12": run_v8_12_500_constrained_random_convs();
            "V8.13": run_v8_13_1000_nightly_regression();
            "V8.14": run_v8_14_random_tail_biased_regression();
            "V8.15": run_v8_15_random_p_tile_boundary_biased();
            "V8.16": run_v8_16_random_residency_boundary_biased();
            "V8.17": run_v8_17_random_arithmetic_extreme_biased();
            "V8.18": run_v8_18_random_saturation_biased();
            "V8.19": run_v8_19_random_padding_stride_combos();
            "V8.20": run_v8_20_random_memory_timing_seed_sweep();
            "V8.21": run_v8_21_100_runs_without_reset();
            "V8.22": run_v8_22_alternating_tiny_large_layer();
            "V8.23": run_v8_23_alternating_residency_streaming();
            "V8.24": run_v8_24_alternating_rgb_native();
            "V8.25": run_v8_25_reset_between_random_runs();
            "V8.26": run_v8_26_reset_during_random_phase();
            "V8.27": run_v8_27_vgg16_conv1_1_rgb();
            "V8.28": run_v8_28_vgg16_conv3_1_native();
            default: $fatal(1, "[TB] Testcase %s is not implemented in this testbench", selected_test);
        endcase

        $display("[TB] Selected testcase completed.");
        $finish;
    end

    initial begin : global_watchdog
        string watchdog_test_id;
        longint unsigned watchdog_cycles;
        watchdog_test_id = "V1.1";
        if (!$value$plusargs("TEST_ID=%s",watchdog_test_id))
            watchdog_test_id = "V1.1";
        watchdog_cycles = TB_DEFAULT_TIMEOUT;
        // Retain the pre-existing repeated-run watchdog budgets.
        case (watchdog_test_id)
            "V8.11": watchdog_cycles = 64'd201000 * 100  + TB_DEFAULT_TIMEOUT;
            "V8.12": watchdog_cycles = 64'd201000 * 500  + TB_DEFAULT_TIMEOUT;
            "V8.13": watchdog_cycles = 64'd201000 * 1000 + TB_DEFAULT_TIMEOUT;
            "V8.20": watchdog_cycles = 64'd201000 * 500  + TB_DEFAULT_TIMEOUT;
            "V8.22": watchdog_cycles = 64'd201000 * 500  + TB_DEFAULT_TIMEOUT;
            default: ;
        endcase
        // Dedicated upper bound for the two image-scale jobs.
        if (watchdog_test_id == "V8.27" || watchdog_test_id == "V8.28")
            watchdog_cycles = 64'd200000100;
        #(watchdog_cycles * TB_CLK_PERIOD_NS);
        $fatal(1,"[TB][WATCHDOG] global timeout %s at %0d cycles",
               watchdog_test_id,watchdog_cycles);
    end

endmodule

`include "../npu_defs.svh"

module npu_controller (
    input  logic        clk,
    input  logic        rst_n,

    // Command
    input  logic        start_pulse,
    output logic        npu_start_ready,

    // Programming registers
    input  logic        cfg_weight_residency_en,
    input  logic        cfg_input_rgb888_en,
    input  logic [31:0] cfg_input_base,
    input  logic [31:0] cfg_weight_base,
    input  logic [31:0] cfg_bias_base,
    input  logic [31:0] cfg_output_base,
    input  logic [15:0] cfg_input_h,
    input  logic [15:0] cfg_input_w,
    input  logic [15:0] cfg_input_c,
    input  logic [15:0] cfg_output_h,
    input  logic [15:0] cfg_output_w,
    input  logic [15:0] cfg_output_c,
    input  logic [7:0]  cfg_kernel_h,
    input  logic [7:0]  cfg_kernel_w,
    input  logic [7:0]  cfg_stride_h,
    input  logic [7:0]  cfg_stride_w,
    input  logic [7:0]  cfg_pad_h,
    input  logic [7:0]  cfg_pad_w,
    input  logic [15:0] cfg_p_tile_h,
    input  logic [15:0] cfg_p_tile_w,
    input  logic signed [31:0] cfg_requant_mul,
    input  logic [5:0]  cfg_requant_shift,

    // Status
    output logic        npu_busy,
    output logic        npu_done,

    // Frozen runtime configuration
    output logic        run_weight_residency_en,
    output logic        run_input_rgb888_en,
    output logic [31:0] run_input_base,
    output logic [31:0] run_weight_base,
    output logic [31:0] run_bias_base,
    output logic [31:0] run_output_base,
    output logic [15:0] run_input_h,
    output logic [15:0] run_input_w,
    output logic [15:0] run_input_c,
    output logic [15:0] run_output_h,
    output logic [15:0] run_output_w,
    output logic [15:0] run_output_c,
    output logic [7:0]  run_kernel_h,
    output logic [7:0]  run_kernel_w,
    output logic [7:0]  run_stride_h,
    output logic [7:0]  run_stride_w,
    output logic [7:0]  run_pad_h,
    output logic [7:0]  run_pad_w,
    output logic [15:0] run_p_tile_h,
    output logic [15:0] run_p_tile_w,
    output logic signed [31:0] run_requant_mul,
    output logic [5:0]  run_requant_shift,

    // Current compute/load context
    output logic [15:0] current_oc_base,
    output logic [15:0] current_p_tile_oh,
    output logic [15:0] current_p_tile_ow,
    output logic [15:0] current_p_tile_h,
    output logic [15:0] current_p_tile_w,

    output logic [15:0] load_c_base,
    output logic [15:0] compute_c_base,
    output logic        load_bank,
    output logic        compute_bank,

    // WBUF slot-window bases consumed by npu_addr_gen.
    // Residency uses alternating PING/PONG sets and shared slot indices.
    // Streaming places the active C_BLOCK at Slot 0 of its selected set.
    output logic [15:0] load_wbuf_resident_icb_base,
    output logic [15:0] compute_wbuf_resident_icb_base,

    output logic [`NPU_C_BLOCK-1:0]       load_ic_valid_mask,
    output logic [`NPU_C_BLOCK-1:0]       compute_ic_valid_mask,
    output logic [`NPU_OC_PARALLEL-1:0]   oc_valid_mask,

    // Output-buffer producer bank used by postprocess
    output logic        postprocess_obuf_bank,

    // Stage handshakes
    output logic        bias_load_start,
    input  logic        bias_load_done,

    output logic        psum_clear_start,
    input  logic        psum_clear_done,

    output logic        input_load_start,
    input  logic        input_load_done,

    output logic        weight_load_start,
    input  logic        weight_load_done,

    output logic        compute_start,
    input  logic        compute_done,

    output logic        postprocess_start,
    input  logic        postprocess_done,

    // Independent output-store worker. Store context is latched
    // per OBUF bank when postprocess completes.
    output logic        output_store_start,
    input  logic        output_store_done,
    output logic        output_store_bank,
    output logic [15:0] output_store_oc_base,
    output logic [15:0] output_store_p_tile_oh,
    output logic [15:0] output_store_p_tile_ow,
    output logic [15:0] output_store_p_tile_h,
    output logic [15:0] output_store_p_tile_w,
    output logic [`NPU_OC_PARALLEL-1:0] output_store_oc_valid_mask
);

    // ========================================================
    // Main scheduler
    // ========================================================
    typedef enum logic [3:0] {
        MAIN_IDLE,
        MAIN_LOAD_BIAS,
        MAIN_WAIT_OBUF,
        MAIN_PSUM_CLEAR,
        MAIN_PREFILL_INPUT,
        MAIN_PREFILL_WEIGHT,
        MAIN_RUN_LAUNCH,
        MAIN_RUN_PREFETCH_INPUT,
        MAIN_RUN_PREFETCH_WEIGHT,
        MAIN_RUN_WAIT,
        MAIN_RUN_LAST_WAIT,
        MAIN_POSTPROCESS,
        MAIN_NEXT_PTILE,
        MAIN_NEXT_OCTILE,
        MAIN_DRAIN_OUTPUT,
        MAIN_DONE
    } main_state_t;

    main_state_t main_state_q, main_state_d;

    // ========================================================
    // Independent output-store scheduler
    // ========================================================
    typedef enum logic [1:0] {
        OUT_IDLE,
        OUT_START,
        OUT_WAIT
    } out_state_t;

    out_state_t out_state_q, out_state_d;

    // OBUF ownership: 0 = FREE, 1 = READY/STORING.
    logic [1:0] obuf_busy_q;
    logic       producer_bank_q;

    // Per-bank store context. This decouples output writes from
    // the live main-scheduler OC/P_TILE counters.
    logic [15:0] obuf_oc_base_q [0:1];
    logic [15:0] obuf_oh_q      [0:1];
    logic [15:0] obuf_ow_q      [0:1];
    logic [15:0] obuf_h_q       [0:1];
    logic [15:0] obuf_w_q       [0:1];
    logic [`NPU_OC_PARALLEL-1:0] obuf_oc_mask_q [0:1];

    logic store_bank_q;

    logic compute_done_seen_q;
    logic prefetch_done_seen_q;

    logic current_compute_last_cblock;
    logic last_p_tile;
    logic last_oc_tile;
    logic any_obuf_busy;
    logic producer_bank_free;
    logic need_weight_load;

    logic [31:0] cfg_num_ic_blocks;
    logic [31:0] residency_slots_per_set;
    logic [63:0] residency_bytes_calc;

    integer ic_lane;
    integer oc_lane;

    // ========================================================
    // START / BUSY
    // ========================================================
    always_comb begin
        npu_start_ready = (main_state_q == MAIN_IDLE) && !any_obuf_busy;
        npu_busy        = (main_state_q != MAIN_IDLE) || any_obuf_busy;
    end

    // ========================================================
    // Weight-residency capacity
    //
    // C_BLOCKs alternate between the two WBUF sets:
    //   PING: C_BLOCK 0, 2, 4, ...
    //   PONG: C_BLOCK 1, 3, 5, ...
    //
    // PING receives the extra slot when the block count is odd.
    // Therefore, ceil(N / 2) slots is the maximum occupancy of
    // either WBUF set.
    // ========================================================
    always_comb begin
        // Count padded physical IC blocks.
        cfg_num_ic_blocks =
            ($unsigned(cfg_input_c) + (`NPU_C_BLOCK - 1))
            >> `NPU_C_BLOCK_LOG2;

        residency_slots_per_set =
            (cfg_num_ic_blocks + 1) >> 1;

        // Bytes required in the more heavily occupied WBUF set.
        // Use 64-bit operands to avoid intermediate overflow.
        residency_bytes_calc =
            64'($unsigned(residency_slots_per_set))
            * 64'(`NPU_C_BLOCK)
            * 64'(`NPU_OC_PARALLEL)
            * 64'($unsigned(cfg_kernel_h))
            * 64'($unsigned(cfg_kernel_w));
    end

    // ========================================================
    // Runtime configuration snapshot
    // ========================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            run_weight_residency_en <= 1'b0;
            run_input_rgb888_en     <= 1'b0;
            run_input_base          <= 32'd0;
            run_weight_base         <= 32'd0;
            run_bias_base           <= 32'd0;
            run_output_base         <= 32'd0;
            run_input_h             <= 16'd0;
            run_input_w             <= 16'd0;
            run_input_c             <= 16'd0;
            run_output_h            <= 16'd0;
            run_output_w            <= 16'd0;
            run_output_c            <= 16'd0;
            run_kernel_h            <= 8'd0;
            run_kernel_w            <= 8'd0;
            run_stride_h            <= 8'd0;
            run_stride_w            <= 8'd0;
            run_pad_h               <= 8'd0;
            run_pad_w               <= 8'd0;
            run_p_tile_h            <= 16'd0;
            run_p_tile_w            <= 16'd0;
            run_requant_mul         <= 32'sd0;
            run_requant_shift       <= 6'd0;

        end else if (npu_start_ready && start_pulse) begin
            run_input_rgb888_en <= cfg_input_rgb888_en;
            run_input_base      <= cfg_input_base;
            run_weight_base     <= cfg_weight_base;
            run_bias_base       <= cfg_bias_base;
            run_output_base     <= cfg_output_base;
            run_input_h         <= cfg_input_h;
            run_input_w         <= cfg_input_w;
            run_input_c         <= cfg_input_c;
            run_output_h        <= cfg_output_h;
            run_output_w        <= cfg_output_w;
            run_output_c        <= cfg_output_c;
            run_kernel_h        <= cfg_kernel_h;
            run_kernel_w        <= cfg_kernel_w;
            run_stride_h        <= cfg_stride_h;
            run_stride_w        <= cfg_stride_w;
            run_pad_h           <= cfg_pad_h;
            run_pad_w           <= cfg_pad_w;
            run_p_tile_h        <= cfg_p_tile_h;
            run_p_tile_w        <= cfg_p_tile_w;
            run_requant_mul     <= cfg_requant_mul;
            run_requant_shift   <= cfg_requant_shift;

            // If either kernel dimension is zero, Residency is not
            // enabled. Normal legal configurations use nonzero KH/KW.
            run_weight_residency_en <= cfg_weight_residency_en
                && (cfg_kernel_h != 8'd0)
                && (cfg_kernel_w != 8'd0)
                && (residency_bytes_calc <= `NPU_WEIGHT_BUF_BYTES);
        end
    end

    // ========================================================
    // Current tile geometry / masks
    // ========================================================
    always_comb begin
        if ((current_p_tile_oh + run_p_tile_h) <= run_output_h)
            current_p_tile_h = run_p_tile_h;
        else
            current_p_tile_h = run_output_h - current_p_tile_oh;

        if ((current_p_tile_ow + run_p_tile_w) <= run_output_w)
            current_p_tile_w = run_p_tile_w;
        else
            current_p_tile_w = run_output_w - current_p_tile_ow;

        current_compute_last_cblock =
            (compute_c_base + `NPU_C_BLOCK) >= run_input_c;

        last_p_tile =
            ((current_p_tile_ow + run_p_tile_w) >= run_output_w)
            && ((current_p_tile_oh + run_p_tile_h) >= run_output_h);

        last_oc_tile =
            (current_oc_base + `NPU_OC_PARALLEL) >= run_output_c;

        any_obuf_busy      = |obuf_busy_q;
        producer_bank_free = !obuf_busy_q[producer_bank_q];

        need_weight_load = !run_weight_residency_en
            || ((current_p_tile_oh == 16'd0) && (current_p_tile_ow == 16'd0));
    end

    always_comb begin
        load_ic_valid_mask    = '0;
        compute_ic_valid_mask = '0;

        for (ic_lane = 0; ic_lane < `NPU_C_BLOCK; ic_lane = ic_lane + 1) begin
            if ((load_c_base + ic_lane) < run_input_c)
                load_ic_valid_mask[ic_lane] = 1'b1;

            if ((compute_c_base + ic_lane) < run_input_c)
                compute_ic_valid_mask[ic_lane] = 1'b1;
        end
    end

    always_comb begin
        oc_valid_mask = '0;

        for (oc_lane = 0; oc_lane < `NPU_OC_PARALLEL; oc_lane = oc_lane + 1) begin
            if ((current_oc_base + oc_lane) < run_output_c)
                oc_valid_mask[oc_lane] = 1'b1;
        end
    end

    // ========================================================
    // WBUF slot-window bases consumed by npu_addr_gen
    //
    // Residency:
    //   resident base = 0
    //   relative C_BLOCK index determines both Set parity and Slot:
    //     Set  = relative_icb % 2 (selected by load_bank/compute_bank)
    //     Slot = relative_icb / 2 (calculated in npu_addr_gen)
    //
    // Streaming:
    //   each transaction stores one C_BLOCK at Slot 0.
    // ========================================================
    always_comb begin
        if (run_weight_residency_en) begin
            load_wbuf_resident_icb_base     = 16'd0;
            compute_wbuf_resident_icb_base  = 16'd0;
        end else begin
            load_wbuf_resident_icb_base =
                load_c_base >> `NPU_C_BLOCK_LOG2;

            compute_wbuf_resident_icb_base =
                compute_c_base >> `NPU_C_BLOCK_LOG2;
        end
    end

    assign postprocess_obuf_bank = producer_bank_q;

    // ========================================================
    // Main state register
    // ========================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            main_state_q <= MAIN_IDLE;
        else
            main_state_q <= main_state_d;
    end

    // ========================================================
    // Output scheduler state register
    // ========================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            out_state_q <= OUT_IDLE;
        else
            out_state_q <= out_state_d;
    end

    // ========================================================
    // Sticky DONE
    // ========================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            npu_done <= 1'b0;
        else if (npu_start_ready && start_pulse)
            npu_done <= 1'b0;
        else if (main_state_q == MAIN_DONE)
            npu_done <= 1'b1;
    end

    // ========================================================
    // Main counters and C_BLOCK ping-pong ownership
    //
    // load_bank / compute_bank select the physical PING/PONG set.
    // The existing handoff alternates sets for every C_BLOCK in both
    // Streaming and Residency modes. Residency changes the Slot mapping,
    // not this set-ownership schedule.
    // ========================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            current_oc_base   <= 16'd0;
            current_p_tile_oh <= 16'd0;
            current_p_tile_ow <= 16'd0;
            compute_c_base    <= 16'd0;
            load_c_base       <= 16'd0;
            compute_bank      <= 1'b0;
            load_bank         <= 1'b0;

        end else begin
            if (npu_start_ready && start_pulse) begin
                current_oc_base   <= 16'd0;
                current_p_tile_oh <= 16'd0;
                current_p_tile_ow <= 16'd0;
                compute_c_base    <= 16'd0;
                load_c_base       <= 16'd0;
                compute_bank      <= 1'b0;
                load_bank         <= 1'b0;
            end

            // Every P_TILE starts by preloading CB0 into PING.
            else if ((main_state_q != MAIN_PSUM_CLEAR)
                     && (main_state_d == MAIN_PSUM_CLEAR)) begin
                compute_c_base <= 16'd0;
                load_c_base    <= 16'd0;
                compute_bank   <= 1'b0;
                load_bank      <= 1'b0;
            end

            // Initial weight load is complete.
            else if ((main_state_q == MAIN_PREFILL_WEIGHT)
                     && weight_load_done) begin
                compute_c_base <= 16'd0;
                compute_bank   <= load_bank;

                if (`NPU_C_BLOCK < run_input_c) begin
                    load_c_base <= `NPU_C_BLOCK;
                    load_bank   <= ~load_bank;
                end
            end

            // Residency hit on a later P_TILE: only Input is loaded.
            else if ((main_state_q == MAIN_PREFILL_INPUT)
                     && input_load_done
                     && !need_weight_load) begin
                compute_c_base <= 16'd0;
                compute_bank   <= load_bank;

                if (`NPU_C_BLOCK < run_input_c) begin
                    load_c_base <= `NPU_C_BLOCK;
                    load_bank   <= ~load_bank;
                end
            end

            // Current Compute and next-C_BLOCK prefetch are complete.
            else if ((main_state_q == MAIN_RUN_WAIT)
                     && (compute_done_seen_q || compute_done)
                     && prefetch_done_seen_q) begin
                compute_c_base <= load_c_base;
                compute_bank   <= load_bank;

                if ((load_c_base + `NPU_C_BLOCK) < run_input_c) begin
                    load_c_base <= load_c_base + `NPU_C_BLOCK;
                    load_bank   <= compute_bank;
                end
            end

            // Move spatial tile after Postprocess has produced OBUF.
            else if (main_state_q == MAIN_NEXT_PTILE) begin
                compute_c_base <= 16'd0;
                load_c_base    <= 16'd0;
                compute_bank   <= 1'b0;
                load_bank      <= 1'b0;

                if (!last_p_tile) begin
                    if ((current_p_tile_ow + run_p_tile_w) < run_output_w)
                        current_p_tile_ow <= current_p_tile_ow + run_p_tile_w;
                    else begin
                        current_p_tile_ow <= 16'd0;
                        current_p_tile_oh <= current_p_tile_oh + run_p_tile_h;
                    end
                end
            end

            // OC can advance independently of pending output stores because
            // each OBUF bank owns a latched store context.
            else if (main_state_q == MAIN_NEXT_OCTILE) begin
                current_p_tile_oh <= 16'd0;
                current_p_tile_ow <= 16'd0;
                compute_c_base    <= 16'd0;
                load_c_base       <= 16'd0;
                compute_bank      <= 1'b0;
                load_bank         <= 1'b0;

                if (!last_oc_tile)
                    current_oc_base <= current_oc_base + `NPU_OC_PARALLEL;
            end
        end
    end

    // ========================================================
    // Completion latches for C_BLOCK overlap
    // ========================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            compute_done_seen_q  <= 1'b0;
            prefetch_done_seen_q <= 1'b0;

        end else begin
            if (main_state_q == MAIN_RUN_LAUNCH) begin
                compute_done_seen_q  <= 1'b0;
                prefetch_done_seen_q <= 1'b0;
            end else begin
                if (compute_done)
                    compute_done_seen_q <= 1'b1;

                if ((main_state_q == MAIN_RUN_PREFETCH_WEIGHT)
                    && weight_load_done)
                    prefetch_done_seen_q <= 1'b1;

                if ((main_state_q == MAIN_RUN_PREFETCH_INPUT)
                    && input_load_done
                    && !need_weight_load)
                    prefetch_done_seen_q <= 1'b1;
            end
        end
    end

    // ========================================================
    // OBUF producer/consumer ownership and store contexts
    // ========================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            obuf_busy_q      <= 2'b00;
            producer_bank_q  <= 1'b0;
            store_bank_q     <= 1'b0;

            obuf_oc_base_q[0] <= 16'd0; obuf_oc_base_q[1] <= 16'd0;
            obuf_oh_q[0]      <= 16'd0; obuf_oh_q[1]      <= 16'd0;
            obuf_ow_q[0]      <= 16'd0; obuf_ow_q[1]      <= 16'd0;
            obuf_h_q[0]       <= 16'd0; obuf_h_q[1]       <= 16'd0;
            obuf_w_q[0]       <= 16'd0; obuf_w_q[1]       <= 16'd0;
            obuf_oc_mask_q[0] <= '0;    obuf_oc_mask_q[1] <= '0;

        end else begin
            if (npu_start_ready && start_pulse) begin
                obuf_busy_q     <= 2'b00;
                producer_bank_q <= 1'b0;
                store_bank_q    <= 1'b0;

            end else begin
                // Postprocess completion publishes the producer bank.
                if ((main_state_q == MAIN_POSTPROCESS) && postprocess_done) begin
                    obuf_busy_q[producer_bank_q] <= 1'b1;
                    obuf_oc_base_q[producer_bank_q] <= current_oc_base;
                    obuf_oh_q[producer_bank_q]      <= current_p_tile_oh;
                    obuf_ow_q[producer_bank_q]      <= current_p_tile_ow;
                    obuf_h_q[producer_bank_q]       <= current_p_tile_h;
                    obuf_w_q[producer_bank_q]       <= current_p_tile_w;
                    obuf_oc_mask_q[producer_bank_q] <= oc_valid_mask;
                    producer_bank_q <= ~producer_bank_q;         
                end

                // Output-store scheduler claims one READY bank.
                if ((out_state_q == OUT_IDLE) && any_obuf_busy) begin
                    if (obuf_busy_q[0])
                        store_bank_q <= 1'b0;
                    else
                        store_bank_q <= 1'b1;
                end

                // Store completion frees only the consumed bank.
                if ((out_state_q == OUT_WAIT) && output_store_done)
                    obuf_busy_q[store_bank_q] <= 1'b0;
            end
        end
    end

    // ========================================================
    // Main scheduler next-state logic
    // ========================================================
    always_comb begin
        main_state_d = main_state_q;

        case (main_state_q)
            MAIN_IDLE: begin
                if (start_pulse)
                    main_state_d = MAIN_LOAD_BIAS;
            end

            MAIN_LOAD_BIAS: begin
                if (bias_load_done)
                    main_state_d = MAIN_WAIT_OBUF;
            end

            // Do not start a P_TILE unless the selected producer bank is FREE.
            MAIN_WAIT_OBUF: begin
                if (producer_bank_free)
                    main_state_d = MAIN_PSUM_CLEAR;
            end

            MAIN_PSUM_CLEAR: begin
                if (psum_clear_done)
                    main_state_d = MAIN_PREFILL_INPUT;
            end

            MAIN_PREFILL_INPUT: begin
                if (input_load_done) begin
                    if (need_weight_load)
                        main_state_d = MAIN_PREFILL_WEIGHT;
                    else
                        main_state_d = MAIN_RUN_LAUNCH;
                end
            end

            MAIN_PREFILL_WEIGHT: begin
                if (weight_load_done)
                    main_state_d = MAIN_RUN_LAUNCH;
            end

            MAIN_RUN_LAUNCH: begin
                if (current_compute_last_cblock)
                    main_state_d = MAIN_RUN_LAST_WAIT;
                else
                    main_state_d = MAIN_RUN_PREFETCH_INPUT;
            end

            MAIN_RUN_PREFETCH_INPUT: begin
                if (input_load_done) begin
                    if (need_weight_load)
                        main_state_d = MAIN_RUN_PREFETCH_WEIGHT;
                    else
                        main_state_d = MAIN_RUN_WAIT;
                end
            end

            MAIN_RUN_PREFETCH_WEIGHT: begin
                if (weight_load_done)
                    main_state_d = MAIN_RUN_WAIT;
            end

            MAIN_RUN_WAIT: begin
                if ((compute_done_seen_q || compute_done)
                    && prefetch_done_seen_q)
                    main_state_d = MAIN_RUN_LAUNCH;
            end

            MAIN_RUN_LAST_WAIT: begin
                if (compute_done_seen_q || compute_done)
                    main_state_d = MAIN_POSTPROCESS;
            end

            MAIN_POSTPROCESS: begin
                if (postprocess_done)
                    main_state_d = MAIN_NEXT_PTILE;
            end

            MAIN_NEXT_PTILE: begin
                if (last_p_tile)
                    main_state_d = MAIN_NEXT_OCTILE;
                else
                    main_state_d = MAIN_WAIT_OBUF;
            end

            MAIN_NEXT_OCTILE: begin
                if (last_oc_tile)
                    main_state_d = MAIN_DRAIN_OUTPUT;
                else
                    main_state_d = MAIN_LOAD_BIAS;
            end

            // Final job completion waits until both OBUF banks have been stored.
            MAIN_DRAIN_OUTPUT: begin
                if (!any_obuf_busy)
                    main_state_d = MAIN_DONE;
            end

            MAIN_DONE: begin
                main_state_d = MAIN_IDLE;
            end

            default: main_state_d = MAIN_IDLE;
        endcase
    end

    // ========================================================
    // Independent output-store scheduler
    // ========================================================
    always_comb begin
        out_state_d = out_state_q;

        case (out_state_q)
            OUT_IDLE: begin
                if (any_obuf_busy)
                    out_state_d = OUT_START;
            end

            OUT_START: begin
                out_state_d = OUT_WAIT;
            end

            OUT_WAIT: begin
                if (output_store_done)
                    out_state_d = OUT_IDLE;
            end

            default: out_state_d = OUT_IDLE;
        endcase
    end

    // ========================================================
    // Worker request levels
    //
    // These are held for the lifetime of the corresponding
    // controller state. A worker accepts the request only while
    // idle, then ignores it while busy.
    // ========================================================
    always_comb begin
        bias_load_start    = (main_state_q == MAIN_LOAD_BIAS);
        psum_clear_start   = (main_state_q == MAIN_PSUM_CLEAR);

        input_load_start   = (main_state_q == MAIN_PREFILL_INPUT)
                          || (main_state_q == MAIN_RUN_PREFETCH_INPUT);

        weight_load_start  = (main_state_q == MAIN_PREFILL_WEIGHT)
                          || (main_state_q == MAIN_RUN_PREFETCH_WEIGHT);

        // One pulse starts the Compute Sequencer for one C_BLOCK.
        // The Sequencer issues the per-position requests through C0-C3.
        // compute_done must return only after the final C3 MAC commit.
        compute_start      = (main_state_q == MAIN_RUN_LAUNCH);
        postprocess_start  = (main_state_q == MAIN_POSTPROCESS);

        // OUT_START is intentionally one cycle long.
        output_store_start = (out_state_q == OUT_START);
    end

    // ========================================================
    // Output-store context mux
    // ========================================================
    always_comb begin
        output_store_bank          = store_bank_q;
        output_store_oc_base       = obuf_oc_base_q[store_bank_q];
        output_store_p_tile_oh     = obuf_oh_q[store_bank_q];
        output_store_p_tile_ow     = obuf_ow_q[store_bank_q];
        output_store_p_tile_h      = obuf_h_q[store_bank_q];
        output_store_p_tile_w      = obuf_w_q[store_bank_q];
        output_store_oc_valid_mask = obuf_oc_mask_q[store_bank_q];
    end

endmodule
`include "../npu_defs.svh"

module npu_mem_engine (
    input  logic clk,
    input  logic rst_n,

    // ============================================================
    // Controller handshakes
    // ============================================================
    input  logic bias_load_start,
    output logic bias_load_done,

    input  logic input_load_start,
    output logic input_load_done,

    input  logic weight_load_start,
    output logic weight_load_done,

    input  logic output_store_start,
    output logic output_store_done,

    // ============================================================
    // Runtime configuration
    // ============================================================
    input  logic        run_input_rgb888_en,
    input  logic        run_weight_residency_en,
    input  logic [31:0] run_output_base,
    input  logic [15:0] run_input_h,
    input  logic [15:0] run_input_w,
    input  logic [15:0] run_output_h,
    input  logic [15:0] run_output_w,
    input  logic [7:0]  run_kernel_h,
    input  logic [7:0]  run_kernel_w,
    input  logic [7:0]  run_stride_h,
    input  logic [7:0]  run_stride_w,

    input  logic [15:0] load_c_base,
    input  logic        load_bank,

    input  logic [15:0] current_p_tile_h,
    input  logic [15:0] current_p_tile_w,

    input  logic [`NPU_OC_PARALLEL-1:0] oc_valid_mask,

    // ============================================================
    // Selected per-bank Output Store context from the Controller.
    // Bank ownership keeps these fields stable for the active Store;
    // no additional context snapshot is required in Memory Engine.
    // ============================================================
    input  logic        output_store_bank,
    input  logic [15:0] output_store_oc_base,
    input  logic [15:0] output_store_p_tile_oh,
    input  logic [15:0] output_store_p_tile_ow,
    input  logic [15:0] output_store_p_tile_h,
    input  logic [15:0] output_store_p_tile_w,
    input  logic [`NPU_OC_PARALLEL-1:0] output_store_oc_valid_mask,

    // ============================================================
    // AddrGen independent Output Store address query
    // Context is already selected per-bank by the Controller. The Store
    // Worker supplies only its current row coordinate; AddrGen performs
    // all output DSRAM address arithmetic.
    // ============================================================
    output logic [15:0] store_p_row,
    input  logic [31:0] store_output_addr,

    // ============================================================
    // Addr Gen: Input
    //
    // input_union_row/col serve two purposes:
    //   1. Query the DSRAM burst starting address.
    //   2. Query the physical IBUF destination for each entry.
    //
    // During the DSRAM command, col = valid_col_start.
    // During local writes, col follows the current entry.
    // ============================================================
    output logic [15:0] input_union_row,
    output logic [15:0] input_union_col,

    input  logic signed [31:0] input_union_origin_h,
    input  logic signed [31:0] input_union_origin_w,
    input  logic        [31:0] input_union_h,
    input  logic        [31:0] input_union_w,

    input  logic        input_in_bounds,
    input  logic [31:0] input_native_addr,
    input  logic [31:0] input_rgb_addr,

    // ============================================================
    // Addr Gen: Weight
    //
    // The current beat index determines IC/KH/KW.
    // Two 32-bit DSRAM beats form one eight-byte WBUF row.
    // ============================================================
    output logic [`NPU_C_BLOCK_LOG2-1:0]     weight_ic_lane,
    output logic [7:0]                       weight_kh,
    output logic [7:0]                       weight_kw,
    output logic [`NPU_OC_PARALLEL_LOG2-1:0] weight_oc_lane,
    input  logic [31:0]                      weight_addr,

    // ============================================================
    // Addr Gen: Bias
    // ============================================================
    output logic [`NPU_OC_PARALLEL_LOG2-1:0] bias_oc_lane,
    input  logic [31:0] bias_addr,

    // ============================================================
    // DSRAM READ channel
    //
    // arlen is a count of 32-bit beats, not beats-minus-one.
    // ============================================================
    output logic        mem_arvalid,
    input  logic        mem_arready,
    output logic [31:0] mem_araddr,
    output logic [15:0] mem_arlen,

    input  logic        mem_rvalid,
    output logic        mem_rready,
    input  logic [31:0] mem_rdata,
    input  logic        mem_rlast,

    // ============================================================
    // DSRAM WRITE channel
    //
    // awlen is a count of 32-bit beats, not beats-minus-one.
    // ============================================================
    output logic        mem_awvalid,
    input  logic        mem_awready,
    output logic [31:0] mem_awaddr,
    output logic [15:0] mem_awlen,

    output logic        mem_wvalid,
    input  logic        mem_wready,
    output logic [31:0] mem_wdata,
    output logic [3:0]  mem_wstrb,
    output logic        mem_wlast,

    // ============================================================
    // IBUF physical write port
    //
    // Ping/Pong x 8 banks x 64 rows x 32 bits.
    // One logical 64-bit entry is written in two cycles.
    // ============================================================
    output logic        ibuf_we,
    output logic        ibuf_wbank,
    output logic [5:0]  ibuf_waddr,
    output logic [31:0] ibuf_wdata,

    // Logical-entry counts used by npu_addr_gen.
    output logic [5:0] load_ibuf_bank_count [0:7],
    output logic       load_ibuf_half,

    // Incremental Input-load Bank mapping terms for npu_addr_gen.
    output logic [2:0] load_row_bank_base,
    output logic [2:0] load_col_q_mod8,

    // IBUF Row-Base Meta write port.
    output logic       ibuf_meta_we,
    output logic       ibuf_meta_wpp,
    output logic [2:0] ibuf_meta_wslot,
    output logic [4:0] ibuf_meta_wbase [0:7],

    // IBUF destination calculated by npu_addr_gen.
    input  logic [2:0] load_ibuf_dst_bank,
    input  logic [5:0] load_ibuf_dst_addr,
    input  logic       load_ibuf_dst_valid,

    // ============================================================
    // WBUF physical write port
    //
    // Ping/Pong x 8 OC banks x 256 rows x 8 bits.
    //
    // One WBUF write updates all eight OC banks at one Row.
    // ============================================================
    output logic       wbuf_we,
    output logic       wbuf_wbank,
    output logic [7:0] wbuf_waddr,
    output logic [7:0] wbuf_bank_we,
    output logic [7:0] wbuf_wdata [0:7],

    // WBUF destination calculated by npu_addr_gen.
    input  logic [7:0] load_wbuf_dst_row,
    input  logic       load_wbuf_dst_valid,

    // ============================================================
    // Bias Buffer
    // ============================================================
    output logic bbuf_we,
    output logic [`NPU_OC_PARALLEL_LOG2-1:0] bbuf_waddr,
    output logic [31:0] bbuf_wdata,

    // ============================================================
    // OBUF synchronous read port
    // ============================================================
    output logic        obuf_re,
    output logic        obuf_rbank,
    output logic [15:0] obuf_raddr,
    input  logic        obuf_rvalid,
    input  logic [63:0] obuf_rdata
);

    // ============================================================
    // READ scheduler
    // ============================================================
    typedef enum logic [4:0] {
        RD_IDLE,

        RD_BIAS_CMD,
        RD_BIAS_DATA,

        RD_INPUT_ROW_PREP,
        RD_INPUT_PAD_LEFT,
        RD_INPUT_CMD,
        RD_INPUT_NATIVE_DATA,
        RD_INPUT_RGB_DATA,
        RD_INPUT_PAD_RIGHT,
        RD_INPUT_NEXT_ROW,

        RD_WEIGHT_CMD,
        RD_WEIGHT_DATA
    } rd_state_t;

    rd_state_t rd_state_q;
    rd_state_t rd_state_d;

    // ============================================================
    // Independent WRITE scheduler
    // ============================================================
    typedef enum logic [3:0] {
        WR_IDLE,
        WR_ROW_PREP,
        WR_CMD,
        WR_FETCH,
        WR_WAIT_ENTRY,
        WR_SEND_LO,
        WR_SEND_HI,
        WR_NEXT_ROW
    } wr_state_t;

    wr_state_t wr_state_q;
    wr_state_t wr_state_d;

    // ============================================================
    // READ command ownership
    // ============================================================
    typedef enum logic [1:0] {
        RD_CMD_NONE,
        RD_CMD_BIAS,
        RD_CMD_INPUT,
        RD_CMD_WEIGHT
    } rd_cmd_t;

    rd_cmd_t rd_cmd_q;

    // ============================================================
    // Input geometry
    // ============================================================
    logic [15:0] input_row_q;
    logic [15:0] pad_pos_q;

    // Snapshot the geometry that belongs to the accepted Input Load.
    // Controller tile context may change after this transaction completes;
    // the active Memory Engine transaction uses only these saved values.
    logic signed [31:0] load_union_origin_h_q;
    logic signed [31:0] load_union_origin_w_q;
    logic        [31:0] load_union_h_q;
    logic        [31:0] load_union_w_q;
    logic        [15:0] load_input_h_q;
    logic        [15:0] load_input_w_q;
    logic        [7:0]  load_stride_h_q;
    logic        [7:0]  load_stride_w_q;
    logic        [2:0]  load_tile_w_mod8_q;

    // Incremental quotient/remainder state for the Input Load Bank map.
    // Row base advances only when the row quotient crosses a stride boundary.
    // Column quotient advances once per completed logical 64-bit Entry.
    logic [7:0] row_stride_rem_q;
    logic [2:0] row_bank_base_q;
    logic [7:0] col_stride_rem_q;
    logic [2:0] col_q_mod8_q;
    logic       load_entry_commit;

    logic signed [31:0] global_input_row_s;
    logic signed [31:0] valid_col_start_s;
    logic signed [31:0] valid_col_end_s;

    logic [15:0] valid_col_start;
    logic [15:0] valid_col_end;
    logic [15:0] valid_col_count;

    logic row_in_bounds;
    logic row_has_payload;

    logic [15:0] input_local_base_entry;

    // Native Input: current 32-bit beat within the row burst.
    logic [15:0] native_beat_q;

    // Each bank count is measured in logical 64-bit entries.
    logic [5:0] ibuf_bank_count_q [0:7];

    // Padding entries also require two 32-bit writes.
    logic pad_half_q;

    // RGB888 pixel held while its two IBUF writes complete.
    logic        rgb_entry_pending_q;
    logic        rgb_entry_half_q;
    logic [63:0] rgb_entry_data_q;
    logic [15:0] rgb_entry_pixel_q;

    // ============================================================
    // RGB888 byte reservoir
    // ============================================================
    logic [31:0] rgb_logical_addr;
    logic [31:0] rgb_aligned_addr;
    logic [1:0]  rgb_head_skip;
    logic [1:0]  rgb_head_skip_q;
    logic [31:0] rgb_payload_bytes_q;
    logic [31:0] rgb_payload_bytes;
    logic [31:0] rgb_transfer_bytes;
    logic [15:0] rgb_burst_beats;

    logic [127:0] rgb_fifo_q;
    logic [4:0]   rgb_fifo_count_q;
    logic [31:0]  rgb_raw_byte_index_q;
    logic [31:0]  rgb_payload_accepted_q;
    logic [15:0]  rgb_pixel_q;
    logic         rgb_seen_last_q;

    integer rgb_i;
    integer rgb_push_count;
    logic [31:0] rgb_abs_index;
    logic        rgb_byte_use [0:3];
    logic [7:0]  rgb_push_byte [0:3];

    logic [127:0] rgb_fifo_next;
    logic [4:0]   rgb_fifo_count_next;
    logic [31:0]  rgb_raw_byte_index_next;
    logic [31:0]  rgb_payload_accepted_next;
    logic [15:0]  rgb_pixel_next;
    logic         rgb_seen_last_next;
    logic         rgb_pop_pixel;
    logic [63:0]  rgb_pixel_data;

    // ============================================================
    // Weight bookkeeping
    // ============================================================
    logic [31:0] weight_tile_bytes;
    logic [15:0] weight_tile_beats;
    logic [15:0] weight_beat_q;

    logic [31:0] weight_low_word_q;
    logic [31:0] weight_local_row;

    // ============================================================
    // Bias bookkeeping
    // ============================================================
    logic [15:0] bias_count;
    logic [15:0] bias_beat_q;

    // ============================================================
    // Output Store bookkeeping
    // ============================================================
    logic [15:0] wr_row_q;
    logic [15:0] wr_col_q;

    // Only coordinates/data belong to the Store Worker. The corresponding
    // bank context is owned by Controller and is not duplicated here.
    logic [15:0] wr_row_beats;

    logic [63:0] obuf_hold_q;
    logic        obuf_hold_valid_q;

    logic [3:0] output_lo_wstrb;
    logic [3:0] output_hi_wstrb;

    // ============================================================
    // Input geometry and Addr Gen queries
    // ============================================================
    always_comb begin
        global_input_row_s =
            load_union_origin_h_q + $signed({1'b0, input_row_q});

        row_in_bounds =
            (global_input_row_s >= 0)
            && (global_input_row_s < $signed({1'b0, load_input_h_q}));

        if (load_union_origin_w_q < 0)
            valid_col_start_s = -load_union_origin_w_q;
        else
            valid_col_start_s = 32'sd0;

        valid_col_end_s =
            $signed({1'b0, load_input_w_q}) - load_union_origin_w_q;

        if (valid_col_start_s < 0)
            valid_col_start = 16'd0;
        else if ($unsigned(valid_col_start_s) > load_union_w_q)
            valid_col_start = load_union_w_q[15:0];
        else
            valid_col_start = valid_col_start_s[15:0];

        if (valid_col_end_s < 0)
            valid_col_end = 16'd0;
        else if ($unsigned(valid_col_end_s) > load_union_w_q)
            valid_col_end = load_union_w_q[15:0];
        else
            valid_col_end = valid_col_end_s[15:0];

        if (valid_col_end > valid_col_start)
            valid_col_count = valid_col_end - valid_col_start;
        else
            valid_col_count = 16'd0;

        row_has_payload = row_in_bounds && (valid_col_count != 0);

        input_local_base_entry =
            (input_row_q * load_union_w_q[15:0]) + valid_col_start;

        // The burst command uses the first valid input column.
        input_union_row = input_row_q;
        input_union_col = valid_col_start;

        // Padding writes follow the exact logical union coordinate.
        if ((rd_state_q == RD_INPUT_PAD_LEFT)
            || (rd_state_q == RD_INPUT_PAD_RIGHT)) begin
            input_union_col = pad_pos_q;
        end

        // Native Input: two beats share one logical spatial coordinate.
        else if (rd_state_q == RD_INPUT_NATIVE_DATA) begin
            input_union_col =
                valid_col_start + (native_beat_q >> 1);
        end

        // RGB888: use the pixel index latched with the pending entry.
        else if ((rd_state_q == RD_INPUT_RGB_DATA)
                 && rgb_entry_pending_q) begin
            input_union_col =
                valid_col_start + rgb_entry_pixel_q;
        end

        rgb_logical_addr   = input_rgb_addr;
        rgb_aligned_addr   = {rgb_logical_addr[31:2], 2'b00};
        rgb_head_skip      = rgb_logical_addr[1:0];
        rgb_payload_bytes  = $unsigned(valid_col_count) * 3;
        rgb_transfer_bytes = $unsigned(rgb_head_skip) + rgb_payload_bytes;
        rgb_burst_beats    = (rgb_transfer_bytes + 3) >> 2;

        weight_tile_bytes =
            `NPU_C_BLOCK
            * $unsigned(run_kernel_h)
            * $unsigned(run_kernel_w)
            * `NPU_OC_PARALLEL;

        weight_tile_beats = weight_tile_bytes[17:2];

        bias_count = 16'd0;
        for (int i = 0; i < `NPU_OC_PARALLEL; i++) begin
            bias_count = bias_count + oc_valid_mask[i];
        end
    end

    // ============================================================
    // Addr Gen queries for Weight Load
    //
    // Two 32-bit beats correspond to one (IC, KH, KW) position.
    // The current Row is derived from floor(weight_beat_q / 2).
    //
    // During RD_WEIGHT_CMD, weight_beat_q is zero, so weight_addr
    // points to the first weight in the requested C_BLOCK.
    // ============================================================
    always_comb begin
        weight_local_row = {16'd0, weight_beat_q[15:1]};

        weight_ic_lane = '0;
        weight_kh      = 8'd0;
        weight_kw      = 8'd0;
        weight_oc_lane = '0;

        if ((run_kernel_h != 0) && (run_kernel_w != 0)) begin
            weight_ic_lane =
                weight_local_row
                / ($unsigned(run_kernel_h) * $unsigned(run_kernel_w));

            weight_kh =
                (weight_local_row / $unsigned(run_kernel_w))
                % $unsigned(run_kernel_h);

            weight_kw =
                weight_local_row % $unsigned(run_kernel_w);
        end

        bias_oc_lane = '0;
    end

    // ============================================================
    // IBUF Entry Count and Meta Data
    // ============================================================
    always_comb begin
        for (int b = 0; b < 8; b++) begin
            load_ibuf_bank_count[b] = ibuf_bank_count_q[b];
            ibuf_meta_wbase[b]      = ibuf_bank_count_q[b][4:0];
        end
    end

    // Select which 32-bit half is being written.
    always_comb begin
        load_ibuf_half = 1'b0;

        if ((rd_state_q == RD_INPUT_PAD_LEFT)
            || (rd_state_q == RD_INPUT_PAD_RIGHT)) begin
            load_ibuf_half = pad_half_q;
        end else if (rd_state_q == RD_INPUT_NATIVE_DATA) begin
            load_ibuf_half = native_beat_q[0];
        end else if (rd_state_q == RD_INPUT_RGB_DATA) begin
            load_ibuf_half = rgb_entry_half_q;
        end
    end

    // ============================================================
    // Output Store transfer metadata (NOT address generation).
    // AddrGen calculates store_output_addr from the selected OBUF bank's
    // OC base, tile origin and wr_row_q. This worker only decides burst
    // length, byte strobes and when to issue/send each transfer.
    // ============================================================
    always_comb begin
        store_p_row = wr_row_q;
        // AWLEN means 32-bit beat COUNT, not beats-minus-one.
        wr_row_beats = output_store_p_tile_w << 1;
        output_lo_wstrb = output_store_oc_valid_mask[3:0];
        output_hi_wstrb = output_store_oc_valid_mask[7:4];
    end

    // A logical Entry commits after its second 32-bit half. This qualifier
    // advances only the Column quotient tracker; the existing Bank Count
    // update statements below are intentionally left unchanged.
    always_comb begin
        load_entry_commit = 1'b0;

        if (((rd_state_q == RD_INPUT_PAD_LEFT)
             || (rd_state_q == RD_INPUT_PAD_RIGHT))
            && pad_half_q) begin
            load_entry_commit = 1'b1;
        end else if ((rd_state_q == RD_INPUT_NATIVE_DATA)
                     && mem_rvalid && mem_rready
                     && native_beat_q[0]) begin
            load_entry_commit = 1'b1;
        end else if ((rd_state_q == RD_INPUT_RGB_DATA)
                     && rgb_entry_pending_q
                     && rgb_entry_half_q) begin
            load_entry_commit = 1'b1;
        end
    end

    assign load_row_bank_base = row_bank_base_q;
    assign load_col_q_mod8    = col_q_mod8_q;

    // ============================================================
    // READ and WRITE state registers
    // ============================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            rd_state_q <= RD_IDLE;
        else
            rd_state_q <= rd_state_d;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            wr_state_q <= WR_IDLE;
        else
            wr_state_q <= wr_state_d;
    end

    // ============================================================
    // READ-side transaction state and counters
    // ============================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_cmd_q          <= RD_CMD_NONE;
            input_row_q       <= 16'd0;
            pad_pos_q         <= 16'd0;
            load_union_origin_h_q <= 32'sd0;
            load_union_origin_w_q <= 32'sd0;
            load_union_h_q        <= 32'd0;
            load_union_w_q        <= 32'd0;
            load_input_h_q        <= 16'd0;
            load_input_w_q        <= 16'd0;
            load_stride_h_q       <= 8'd0;
            load_stride_w_q       <= 8'd0;
            load_tile_w_mod8_q    <= 3'd0;
            row_stride_rem_q      <= 8'd0;
            row_bank_base_q       <= 3'd0;
            col_stride_rem_q      <= 8'd0;
            col_q_mod8_q          <= 3'd0;
            native_beat_q         <= 16'd0;
            weight_beat_q     <= 16'd0;
            weight_low_word_q <= 32'd0;
            bias_beat_q       <= 16'd0;
            pad_half_q        <= 1'b0;

            for (int b = 0; b < 8; b++) begin
                ibuf_bank_count_q[b] <= 6'd0;
            end

        end else begin

            // Start a new READ transaction.
            if (rd_state_q == RD_IDLE) begin
                if (bias_load_start) begin
                    rd_cmd_q    <= RD_CMD_BIAS;
                    bias_beat_q <= 16'd0;
                end else if (input_load_start) begin
                    rd_cmd_q    <= RD_CMD_INPUT;
                    input_row_q <= 16'd0;
                    pad_pos_q   <= 16'd0;
                    pad_half_q  <= 1'b0;

                    // Snapshot all geometry used by this Input Load.
                    load_union_origin_h_q <= input_union_origin_h;
                    load_union_origin_w_q <= input_union_origin_w;
                    load_union_h_q        <= input_union_h;
                    load_union_w_q        <= input_union_w;
                    load_input_h_q        <= run_input_h;
                    load_input_w_q        <= run_input_w;
                    load_stride_h_q       <= run_stride_h;
                    load_stride_w_q       <= run_stride_w;
                    load_tile_w_mod8_q    <= current_p_tile_w[2:0];

                    row_stride_rem_q <= 8'd0;
                    row_bank_base_q  <= 3'd0;
                    col_stride_rem_q <= 8'd0;
                    col_q_mod8_q     <= 3'd0;

                    // Each input-load transaction starts a fresh
                    // logical-entry count for its selected IBUF Set.
                    for (int b = 0; b < 8; b++) begin
                        ibuf_bank_count_q[b] <= 6'd0;
                    end

                end else if (weight_load_start) begin
                    rd_cmd_q          <= RD_CMD_WEIGHT;
                    weight_beat_q     <= 16'd0;
                    weight_low_word_q <= 32'd0;
                end
            end

            // Padding: two physical writes per logical entry.
            // The column and bank count advance only on half 1.
            if ((rd_state_q == RD_INPUT_PAD_LEFT)
                || (rd_state_q == RD_INPUT_PAD_RIGHT)) begin

                if (!pad_half_q) begin
                    pad_half_q <= 1'b1;
                end else begin
                    pad_half_q <= 1'b0;
                    pad_pos_q  <= pad_pos_q + 16'd1;

                    ibuf_bank_count_q[load_ibuf_dst_bank]
                        <= ibuf_bank_count_q[load_ibuf_dst_bank] + 6'd1;
                end
            end

            // Start every input-union row at column zero.
            if (rd_state_q == RD_INPUT_ROW_PREP) begin
                pad_pos_q  <= 16'd0;
                pad_half_q <= 1'b0;
            end

            // Right padding starts at the first column after the payload.
            if ((rd_state_q != RD_INPUT_PAD_RIGHT)
                && (rd_state_d == RD_INPUT_PAD_RIGHT)) begin
                pad_pos_q  <= valid_col_end;
                pad_half_q <= 1'b0;
            end

            // Native Input: one count increment after the second beat.
            if ((rd_state_q == RD_INPUT_NATIVE_DATA)
                && mem_rvalid && mem_rready) begin

                if (native_beat_q[0]) begin
                    ibuf_bank_count_q[load_ibuf_dst_bank]
                        <= ibuf_bank_count_q[load_ibuf_dst_bank] + 6'd1;
                end

                native_beat_q <= native_beat_q + 16'd1;
            end

            // RGB888: increment the count after writing the high half.
            if ((rd_state_q == RD_INPUT_RGB_DATA)
                && rgb_entry_pending_q
                && rgb_entry_half_q) begin

                ibuf_bank_count_q[load_ibuf_dst_bank]
                    <= ibuf_bank_count_q[load_ibuf_dst_bank] + 6'd1;
            end

            // Reset the Native beat index when the burst is accepted.
            if ((rd_state_q == RD_INPUT_CMD)
                && mem_arvalid && mem_arready) begin
                native_beat_q <= 16'd0;
            end

            // Save the first 32-bit beat of each WBUF row.
            if ((rd_state_q == RD_WEIGHT_DATA)
                && mem_rvalid && mem_rready) begin

                if (!weight_beat_q[0]) begin
                    weight_low_word_q <= mem_rdata;
                end

                weight_beat_q <= weight_beat_q + 16'd1;
            end

            if ((rd_state_q == RD_WEIGHT_CMD)
                && mem_arvalid && mem_arready) begin
                weight_beat_q <= 16'd0;
            end

            // Bias counter.
            if ((rd_state_q == RD_BIAS_DATA)
                && mem_rvalid && mem_rready) begin
                bias_beat_q <= bias_beat_q + 16'd1;
            end

            // Advance the input-union row after its payload and padding.
            // The quotient changes only when the row stride remainder wraps.
            if (rd_state_q == RD_INPUT_NEXT_ROW) begin
                input_row_q <= input_row_q + 16'd1;

                if (load_stride_h_q != 0) begin
                    if (row_stride_rem_q == (load_stride_h_q - 8'd1)) begin
                        row_stride_rem_q <= 8'd0;
                        row_bank_base_q  <= row_bank_base_q + load_tile_w_mod8_q;
                    end else begin
                        row_stride_rem_q <= row_stride_rem_q + 8'd1;
                    end
                end else begin
                    row_stride_rem_q <= 8'd0;
                    row_bank_base_q  <= 3'd0;
                end
            end

            // Reset the Column quotient at the start of each new union row.
            if (rd_state_q == RD_INPUT_ROW_PREP) begin
                col_stride_rem_q <= 8'd0;
                col_q_mod8_q     <= 3'd0;
            end else if (load_entry_commit) begin
                // Each completed logical Entry advances one union column.
                // The Native/RGB paths advance only on the second 32-bit half.
                if (load_stride_w_q != 0) begin
                    if (col_stride_rem_q == (load_stride_w_q - 8'd1)) begin
                        col_stride_rem_q <= 8'd0;
                        col_q_mod8_q     <= col_q_mod8_q + 3'd1;
                    end else begin
                        col_stride_rem_q <= col_stride_rem_q + 8'd1;
                    end
                end else begin
                    col_stride_rem_q <= 8'd0;
                    col_q_mod8_q     <= 3'd0;
                end
            end
        end
    end

    // ============================================================
    // RGB888 byte reservoir
    //
    // The DSRAM burst is aligned to 32-bit words. Bytes before the
    // requested payload and after its end are discarded.
    //
    // The remaining RGB bytes are grouped into R, G, B pixels.
    // ============================================================
    always_comb begin
        rgb_fifo_next             = rgb_fifo_q;
        rgb_fifo_count_next       = rgb_fifo_count_q;
        rgb_raw_byte_index_next   = rgb_raw_byte_index_q;
        rgb_payload_accepted_next = rgb_payload_accepted_q;
        rgb_pixel_next            = rgb_pixel_q;
        rgb_seen_last_next        = rgb_seen_last_q;

        rgb_pop_pixel = 1'b0;
        rgb_pixel_data = 64'd0;

        // Do not pop another pixel until the previous pixel's two
        // physical IBUF writes have completed.
        if ((rd_state_q == RD_INPUT_RGB_DATA)
            && !rgb_entry_pending_q
            && (rgb_fifo_count_q >= 3)) begin

            rgb_pop_pixel = 1'b1;

            rgb_pixel_data = {
                40'd0,
                rgb_fifo_q[23:16],
                rgb_fifo_q[15:8],
                rgb_fifo_q[7:0]
            };

            rgb_fifo_next       = rgb_fifo_q >> 24;
            rgb_fifo_count_next = rgb_fifo_count_q - 3;
            rgb_pixel_next      = rgb_pixel_q + 16'd1;
        end

        // Apply the pop before appending the useful bytes of the
        // current DSRAM beat.
        if ((rd_state_q == RD_INPUT_RGB_DATA)
            && mem_rvalid && mem_rready) begin

            rgb_push_count = 0;

            for (rgb_i = 0; rgb_i < 4; rgb_i = rgb_i + 1) begin
                rgb_abs_index = rgb_raw_byte_index_q + rgb_i;

                rgb_byte_use[rgb_i] =
                    (rgb_abs_index >= $unsigned(rgb_head_skip_q))
                    && (rgb_abs_index
                        < ($unsigned(rgb_head_skip_q) + rgb_payload_bytes_q));

                case (rgb_i)
                    0: rgb_push_byte[rgb_i] = mem_rdata[7:0];
                    1: rgb_push_byte[rgb_i] = mem_rdata[15:8];
                    2: rgb_push_byte[rgb_i] = mem_rdata[23:16];
                    default: rgb_push_byte[rgb_i] = mem_rdata[31:24];
                endcase

                if (rgb_byte_use[rgb_i]) begin
                    rgb_fifo_next[
                        (rgb_fifo_count_next + rgb_push_count)*8 +: 8
                    ] = rgb_push_byte[rgb_i];

                    rgb_push_count = rgb_push_count + 1;
                end
            end

            rgb_fifo_count_next =
                rgb_fifo_count_next + rgb_push_count;

            rgb_payload_accepted_next =
                rgb_payload_accepted_q + rgb_push_count;

            rgb_raw_byte_index_next =
                rgb_raw_byte_index_q + 4;

            if (mem_rlast)
                rgb_seen_last_next = 1'b1;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rgb_fifo_q             <= 128'd0;
            rgb_fifo_count_q       <= 5'd0;
            rgb_raw_byte_index_q   <= 32'd0;
            rgb_payload_accepted_q <= 32'd0;
            rgb_pixel_q            <= 16'd0;
            rgb_seen_last_q        <= 1'b0;
            rgb_head_skip_q     <= 2'd0;
            rgb_payload_bytes_q <= 32'd0;

        end else if ((rd_state_q == RD_INPUT_CMD)
                     && mem_arvalid && mem_arready) begin

            rgb_fifo_q             <= 128'd0;
            rgb_fifo_count_q       <= 5'd0;
            rgb_raw_byte_index_q   <= 32'd0;
            rgb_payload_accepted_q <= 32'd0;
            rgb_pixel_q            <= 16'd0;
            rgb_seen_last_q        <= 1'b0;
            if(run_input_rgb888_en) begin
                rgb_head_skip_q     <= rgb_head_skip;
                rgb_payload_bytes_q <= rgb_payload_bytes;
            end

        end else if (rd_state_q == RD_INPUT_RGB_DATA) begin

            rgb_fifo_q             <= rgb_fifo_next;
            rgb_fifo_count_q       <= rgb_fifo_count_next;
            rgb_raw_byte_index_q   <= rgb_raw_byte_index_next;
            rgb_payload_accepted_q <= rgb_payload_accepted_next;
            rgb_pixel_q            <= rgb_pixel_next;
            rgb_seen_last_q        <= rgb_seen_last_next;
        end
    end

    // ============================================================
    // RGB logical-entry writer
    //
    // Each pixel is expanded to:
    //   low 32 bits  = R, G, B, 0
    //   high 32 bits = 0, 0, 0, 0
    //
    // Both halves are written, so the entire logical entry is
    // initialized and Bank Count advances exactly once.
    // ============================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rgb_entry_pending_q <= 1'b0;
            rgb_entry_half_q    <= 1'b0;
            rgb_entry_data_q    <= 64'd0;
            rgb_entry_pixel_q   <= 16'd0;

        end else if ((rd_state_q == RD_INPUT_CMD)
                     && mem_arvalid && mem_arready) begin

            rgb_entry_pending_q <= 1'b0;
            rgb_entry_half_q    <= 1'b0;
            rgb_entry_data_q    <= 64'd0;
            rgb_entry_pixel_q   <= 16'd0;

        end else if (rd_state_q == RD_INPUT_RGB_DATA) begin

            if (rgb_pop_pixel) begin
                rgb_entry_pending_q <= 1'b1;
                rgb_entry_half_q    <= 1'b0;
                rgb_entry_data_q    <= rgb_pixel_data;
                rgb_entry_pixel_q   <= rgb_pixel_q;

            end else if (rgb_entry_pending_q) begin

                if (!rgb_entry_half_q) begin
                    rgb_entry_half_q <= 1'b1;
                end else begin
                    rgb_entry_pending_q <= 1'b0;
                    rgb_entry_half_q    <= 1'b0;
                end
            end
        end
    end

    // ============================================================
    // READ next-state
    // ============================================================
    always_comb begin
        rd_state_d = rd_state_q;

        case (rd_state_q)
            RD_IDLE: begin
                if (bias_load_start)
                    rd_state_d = RD_BIAS_CMD;
                else if (input_load_start)
                    rd_state_d = RD_INPUT_ROW_PREP;
                else if (weight_load_start)
                    rd_state_d = RD_WEIGHT_CMD;
            end

            RD_BIAS_CMD: begin
                if (bias_count == 0)
                    rd_state_d = RD_IDLE;
                else if (mem_arvalid && mem_arready)
                    rd_state_d = RD_BIAS_DATA;
            end

            RD_BIAS_DATA: begin
                if (mem_rvalid && mem_rready && mem_rlast)
                    rd_state_d = RD_IDLE;
            end

            RD_INPUT_ROW_PREP: begin
                if (input_row_q >= load_union_h_q[15:0])
                    rd_state_d = RD_IDLE;
                else if (!row_in_bounds)
                    rd_state_d = RD_INPUT_PAD_LEFT;
                else if (valid_col_start != 0)
                    rd_state_d = RD_INPUT_PAD_LEFT;
                else if (row_has_payload)
                    rd_state_d = RD_INPUT_CMD;
                else
                    rd_state_d = RD_INPUT_PAD_RIGHT;
            end

            RD_INPUT_PAD_LEFT: begin
                if (!row_in_bounds) begin
                    if (pad_half_q
                        && (pad_pos_q + 16'd1 >= load_union_w_q[15:0]))
                        rd_state_d = RD_INPUT_NEXT_ROW;

                end else begin
                    if (pad_half_q
                        && (pad_pos_q + 16'd1 >= valid_col_start)) begin

                        if (row_has_payload)
                            rd_state_d = RD_INPUT_CMD;
                        else
                            rd_state_d = RD_INPUT_PAD_RIGHT;
                    end
                end
            end

            RD_INPUT_CMD: begin
                if (mem_arvalid && mem_arready) begin
                    if (run_input_rgb888_en)
                        rd_state_d = RD_INPUT_RGB_DATA;
                    else
                        rd_state_d = RD_INPUT_NATIVE_DATA;
                end
            end

            RD_INPUT_NATIVE_DATA: begin
                if (mem_rvalid && mem_rready && mem_rlast) begin
                    if (valid_col_end < load_union_w_q[15:0])
                        rd_state_d = RD_INPUT_PAD_RIGHT;
                    else
                        rd_state_d = RD_INPUT_NEXT_ROW;
                end
            end

            RD_INPUT_RGB_DATA: begin
                if (rgb_seen_last_q
                    && (rgb_payload_accepted_q >= rgb_payload_bytes)
                    && (rgb_fifo_count_q == 0)
                    && !rgb_entry_pending_q
                    && !rgb_pop_pixel) begin

                    if (valid_col_end < load_union_w_q[15:0])
                        rd_state_d = RD_INPUT_PAD_RIGHT;
                    else
                        rd_state_d = RD_INPUT_NEXT_ROW;
                end
            end

            RD_INPUT_PAD_RIGHT: begin
                if (pad_half_q
                    && (pad_pos_q + 16'd1 >= load_union_w_q[15:0]))
                    rd_state_d = RD_INPUT_NEXT_ROW;
            end

            RD_INPUT_NEXT_ROW: begin
                if (input_row_q + 16'd1 >= load_union_h_q[15:0])
                    rd_state_d = RD_IDLE;
                else
                    rd_state_d = RD_INPUT_ROW_PREP;
            end

            RD_WEIGHT_CMD: begin
                if (mem_arvalid && mem_arready)
                    rd_state_d = RD_WEIGHT_DATA;
            end

            RD_WEIGHT_DATA: begin
                if (mem_rvalid && mem_rready && mem_rlast)
                    rd_state_d = RD_IDLE;
            end

            default: rd_state_d = RD_IDLE;
        endcase
    end

    // ============================================================
    // READ channel outputs and local-buffer writes
    // ============================================================
    always_comb begin
        mem_arvalid = 1'b0;
        mem_araddr  = 32'd0;
        mem_arlen   = 16'd0;
        mem_rready  = 1'b0;

        ibuf_we    = 1'b0;
        ibuf_wbank = load_bank;
        ibuf_waddr = load_ibuf_dst_addr;
        ibuf_wdata = 32'd0;

        ibuf_meta_we   = 1'b0;
        ibuf_meta_wpp  = load_bank;
        // For stride_h=1 boundary is each Row 1..8.
        // For stride_h=2 boundary is each EVEN Row 2..16.
        // Group zero is implicit; G_j is stored at slot j-1.
        ibuf_meta_wslot = ((load_stride_h_q == 8'd2)
                           ? input_row_q[4:1] : input_row_q[3:0]) - 4'd1;

        wbuf_we      = 1'b0;
        wbuf_wbank   = load_bank;
        wbuf_waddr   = load_wbuf_dst_row;
        wbuf_bank_we = 8'h00;

        for (int b = 0; b < 8; b++) begin
            wbuf_wdata[b] = 8'd0;
        end

        bbuf_we    = 1'b0;
        bbuf_waddr = '0;
        bbuf_wdata = 32'd0;

        // ---------------- Bias ----------------
        if (rd_state_q == RD_BIAS_CMD) begin
            mem_arvalid = (bias_count != 0);
            mem_araddr  = bias_addr;
            mem_arlen   = bias_count;
        end

        if (rd_state_q == RD_BIAS_DATA) begin
            mem_rready = 1'b1;

            if (mem_rvalid) begin
                bbuf_we    = 1'b1;
                bbuf_waddr = bias_beat_q[`NPU_OC_PARALLEL_LOG2-1:0];
                bbuf_wdata = mem_rdata;
            end
        end

        // ---------------- V7 IBUF Group Boundary Meta ----------------
        // Snapshot existing Bank Counts only at G1..G8 boundaries.
        // Same state/timing as V6; no new Load datapath arithmetic.
        if ((rd_state_q == RD_INPUT_ROW_PREP)
            && (input_row_q < load_union_h_q[15:0])
            && (input_row_q != 16'd0)
            && (((load_stride_h_q == 8'd2) && !input_row_q[0]
                  && (input_row_q <= 16'd16))
                || ((load_stride_h_q == 8'd1)
                    && (input_row_q <= 16'd8)))) begin
            ibuf_meta_we = 1'b1;
        end

        // ---------------- Padding ----------------
        if ((rd_state_q == RD_INPUT_PAD_LEFT)
            || (rd_state_q == RD_INPUT_PAD_RIGHT)) begin
            ibuf_we    = 1'b1;
            ibuf_wdata = 32'd0;
        end

        // ---------------- Input burst command ----------------
        if (rd_state_q == RD_INPUT_CMD) begin
            mem_arvalid = row_has_payload && input_in_bounds;

            if (run_input_rgb888_en) begin
                mem_araddr = rgb_aligned_addr;
                mem_arlen  = rgb_burst_beats;
            end else begin
                mem_araddr = input_native_addr;
                mem_arlen  = valid_col_count << 1;
            end
        end

        // ---------------- Native Input ----------------
        if (rd_state_q == RD_INPUT_NATIVE_DATA) begin
            mem_rready = 1'b1;

            // Each accepted 32-bit beat writes one physical half.
            if (mem_rvalid && mem_rready) begin
                ibuf_we    = 1'b1;
                ibuf_wdata = mem_rdata;
            end
        end

        // ---------------- RGB888 Input ----------------
        if (rd_state_q == RD_INPUT_RGB_DATA) begin
            // Leave four free bytes in the reservoir for the next beat.
            mem_rready = (rgb_fifo_count_q <= 12);

            if (rgb_entry_pending_q) begin
                ibuf_we = 1'b1;

                if (!rgb_entry_half_q)
                    ibuf_wdata = rgb_entry_data_q[31:0];
                else
                    ibuf_wdata = rgb_entry_data_q[63:32];
            end
        end

        // ---------------- Weight burst command ----------------
        if (rd_state_q == RD_WEIGHT_CMD) begin
            mem_arvalid = 1'b1;
            mem_araddr  = weight_addr;
            mem_arlen   = weight_tile_beats;
        end

        // ---------------- Weight data ----------------
        if (rd_state_q == RD_WEIGHT_DATA) begin
            mem_rready = 1'b1;

            // First beat: save four OC bytes.
            // Second beat: write all eight OC bytes into one WBUF Row.
            if (mem_rvalid && mem_rready && weight_beat_q[0]) begin
                wbuf_we      = 1'b1;
                wbuf_wbank   = load_bank;
                wbuf_waddr   = load_wbuf_dst_row;

                if (load_wbuf_dst_valid)
                    wbuf_bank_we = 8'hFF;

                wbuf_wdata[0] = weight_low_word_q[7:0];
                wbuf_wdata[1] = weight_low_word_q[15:8];
                wbuf_wdata[2] = weight_low_word_q[23:16];
                wbuf_wdata[3] = weight_low_word_q[31:24];

                wbuf_wdata[4] = mem_rdata[7:0];
                wbuf_wdata[5] = mem_rdata[15:8];
                wbuf_wdata[6] = mem_rdata[23:16];
                wbuf_wdata[7] = mem_rdata[31:24];
            end
        end
    end

    // ============================================================
    // READ done pulses
    // ============================================================
    always_comb begin
        bias_load_done   = 1'b0;
        input_load_done  = 1'b0;
        weight_load_done = 1'b0;

        if ((rd_state_q == RD_BIAS_DATA)
            && mem_rvalid && mem_rready && mem_rlast) begin
            bias_load_done = 1'b1;
        end

        if ((rd_cmd_q == RD_CMD_INPUT)
            && (rd_state_q == RD_INPUT_NEXT_ROW)
            && (input_row_q + 16'd1 >= load_union_h_q[15:0])) begin
            input_load_done = 1'b1;
        end

        if ((rd_state_q == RD_WEIGHT_DATA)
            && mem_rvalid && mem_rready && mem_rlast) begin
            weight_load_done = 1'b1;
        end
    end

    // ============================================================
    // WRITE-side registers
    // ============================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_row_q             <= 16'd0;
            wr_col_q             <= 16'd0;
            obuf_hold_q          <= 64'd0;
            obuf_hold_valid_q    <= 1'b0;

        end else begin
            if ((wr_state_q == WR_IDLE) && output_store_start) begin
                wr_row_q             <= 16'd0;
                wr_col_q             <= 16'd0;
                obuf_hold_valid_q    <= 1'b0;
            end

            // Synchronous OBUF response arrives one cycle after WR_FETCH.
            if ((wr_state_q == WR_WAIT_ENTRY) && obuf_rvalid) begin
                obuf_hold_q       <= obuf_rdata;
                obuf_hold_valid_q <= 1'b1;
            end

            // The held 64-bit entry is released only after its high 32-bit
            // beat is accepted; the low beat may have stalled independently.
            if ((wr_state_q == WR_SEND_HI)
                && mem_wvalid && mem_wready) begin
                obuf_hold_valid_q <= 1'b0;
                wr_col_q <= wr_col_q + 16'd1;
            end

            if (wr_state_q == WR_NEXT_ROW) begin
                wr_row_q <= wr_row_q + 16'd1;
                wr_col_q <= 16'd0;
            end
        end
    end

    // ============================================================
    // WRITE next-state
    // ============================================================
    always_comb begin
        wr_state_d = wr_state_q;

        case (wr_state_q)
            WR_IDLE: begin
                if (output_store_start)
                    wr_state_d = WR_ROW_PREP;
            end

            WR_ROW_PREP: begin
                if (wr_row_q >= output_store_p_tile_h)
                    wr_state_d = WR_IDLE;
                else
                    wr_state_d = WR_CMD;
            end

            WR_CMD: begin
                if (mem_awvalid && mem_awready)
                    wr_state_d = WR_FETCH;
            end

            WR_FETCH: begin
                wr_state_d = WR_WAIT_ENTRY;
            end

            WR_WAIT_ENTRY: begin
                if (obuf_rvalid)
                    wr_state_d = WR_SEND_LO;
            end

            WR_SEND_LO: begin
                if (mem_wvalid && mem_wready)
                    wr_state_d = WR_SEND_HI;
            end

            WR_SEND_HI: begin
                if (mem_wvalid && mem_wready) begin
                    if (wr_col_q + 16'd1 >= output_store_p_tile_w)
                        wr_state_d = WR_NEXT_ROW;
                    else
                        wr_state_d = WR_FETCH;
                end
            end

            WR_NEXT_ROW: begin
                if (wr_row_q + 16'd1 >= output_store_p_tile_h)
                    wr_state_d = WR_IDLE;
                else
                    wr_state_d = WR_ROW_PREP;
            end

            default: wr_state_d = WR_IDLE;
        endcase
    end

    // ============================================================
    // WRITE outputs
    // ============================================================
    always_comb begin
        mem_awvalid = 1'b0;
        mem_awaddr  = 32'd0;
        mem_awlen   = 16'd0;

        mem_wvalid = 1'b0;
        mem_wdata  = 32'd0;
        mem_wstrb  = 4'b0000;
        mem_wlast  = 1'b0;

        obuf_re    = 1'b0;
        obuf_rbank = output_store_bank;
        obuf_raddr = 16'd0;

        if (wr_state_q == WR_CMD) begin
            mem_awvalid = 1'b1;
            mem_awaddr  = store_output_addr;
            mem_awlen   = wr_row_beats;
        end

        if (wr_state_q == WR_FETCH) begin
            obuf_re    = 1'b1;
            obuf_rbank = output_store_bank;
            obuf_raddr = wr_row_q * output_store_p_tile_w + wr_col_q;
        end

        if (wr_state_q == WR_SEND_LO) begin
            mem_wvalid = obuf_hold_valid_q;
            mem_wdata  = obuf_hold_q[31:0];
            mem_wstrb  = output_lo_wstrb;
            mem_wlast  = 1'b0;
        end

        if (wr_state_q == WR_SEND_HI) begin
            mem_wvalid = obuf_hold_valid_q;
            mem_wdata  = obuf_hold_q[63:32];
            mem_wstrb  = output_hi_wstrb;
            mem_wlast  =
                (wr_col_q + 16'd1 >= output_store_p_tile_w);
        end
    end

    // ============================================================
    // WRITE done pulse
    // ============================================================
    always_comb begin
        output_store_done =
            (wr_state_q == WR_NEXT_ROW)
            && (wr_row_q + 16'd1 >= output_store_p_tile_h);
    end

    // ============================================================
    // Simulation checks for destination mapping
    //
    // These checks do not add runtime error signals or hardware
    // control logic. Invalid mappings are reported during simulation.
    // ============================================================
`ifndef SYNTHESIS
    always_ff @(posedge clk) begin
        if (rst_n && ibuf_we && !load_ibuf_dst_valid) begin
            $error("IBUF destination is invalid for the current logical entry");
        end

        if (rst_n && wbuf_we && !load_wbuf_dst_valid) begin
            $error("WBUF destination is invalid for the current weight row");
        end

        if (rst_n && (wr_state_q == WR_IDLE) && output_store_start) begin
            if ((output_store_p_tile_h == 0)
                || (output_store_p_tile_w == 0)
                || (({16'd0, output_store_p_tile_h}
                     * {16'd0, output_store_p_tile_w}) > 32)) begin
                $error(
                    "Output Store context must describe a non-empty P_TILE of at most 32 positions"
                );
            end

            if (({1'b0, output_store_p_tile_oh} + {1'b0, output_store_p_tile_h}) > {1'b0,run_output_h}) begin
                $error("Output Store tile exceeds run_output_h");
            end

            if (({1'b0, output_store_p_tile_ow} + {1'b0, output_store_p_tile_w}) > {1'b0,run_output_w}) begin
                $error("Output Store tile exceeds run_output_w");
            end
        end

        if (rst_n && output_store_start && (wr_state_q != WR_IDLE)) begin
            $error("Output Store start asserted while the writer is busy");
        end

    end
`endif

endmodule
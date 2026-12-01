`include "../npu_defs.svh"

// -----------------------------------------------------------------------------
// Compute Sequencer
//
// One compute_start launches one complete C_BLOCK reduction sequence.
// Request order:
//   P_BATCH -> IC -> KH -> KW
//
// Responsibilities:
//   1. Latch the current C_BLOCK execution context.
//   2. Generate one request token per successful req_valid/req_ready handshake.
//   3. Generate P/IC/OC valid masks.
//   4. Keep request context stable during backpressure.
//   5. Wait for the final token to retire from C3 before compute_done.
//
// This module does not generate physical addresses, access SRAM, distribute
// operands, perform MAC operations, or implement postprocessing.
//
// Integration contract:
//   * p_tile_h * p_tile_w <= 32.
//   * kernel_h and kernel_w must be non-zero.
//   * C0 must preserve the request context through C0-C3.
//   * c3_last must identify the final request retiring from C3.
// -----------------------------------------------------------------------------

module compute_sequencer (
    input  logic clk,
    input  logic rst_n,

    // C_BLOCK-level handshake with Main Controller.
    input  logic compute_start,
    output logic compute_start_ready,
    output logic busy,
    output logic compute_done,

    // Current C_BLOCK execution context.
    // Sampled when compute_start is accepted.
    input  logic [15:0] p_tile_h,
    input  logic [15:0] p_tile_w,

    input  logic [7:0] kernel_h,
    input  logic [7:0] kernel_w,
    input  logic [7:0] stride_h,
    input  logic [7:0] stride_w,

    input  logic [`NPU_C_BLOCK-1:0] ic_valid_mask,
    input  logic [`NPU_OC_PARALLEL-1:0] oc_valid_mask,

    input  logic ibuf_compute_pp,
    input  logic wbuf_compute_pp,

    // -------------------------------------------------------------------------
    // Request stream into C0
    // -------------------------------------------------------------------------

    output logic req_valid,
    input  logic req_ready,

    output logic [15:0] req_p_batch_idx,

    output logic [`NPU_C_BLOCK_LOG2-1:0]
                 req_ic_idx,

    output logic [7:0] req_kh_idx,
    output logic [7:0] req_kw_idx,
    output logic [7:0] req_kh_quot,
    output logic [7:0] req_kw_quot,
    output logic [7:0] req_kw_rem,

    output logic [`NPU_P_PARALLEL-1:0]
                 req_p_valid_mask,

    output logic req_ic_valid,

    output logic [`NPU_OC_PARALLEL-1:0]
                 req_oc_valid_mask,

    output logic req_ibuf_pp,
    output logic req_wbuf_pp,

    output logic req_last,

    // -------------------------------------------------------------------------
    // C3 retirement indication
    //
    // These signals describe the token retiring from C3, not the token
    // currently being issued by this sequencer.
    // -------------------------------------------------------------------------

    input logic c3_valid,
    input logic c3_last
);

    // =========================================================================
    // State machine
    // =========================================================================

    typedef enum logic [1:0] {
        SEQ_IDLE,
        SEQ_ISSUE,
        SEQ_DRAIN
    } seq_state_t;

    seq_state_t state_q;

    // =========================================================================
    // Latched execution context
    // =========================================================================

    logic [15:0] p_count_q;
    logic [15:0] num_p_batches_q;

    logic [7:0] kernel_h_q;
    logic [7:0] kernel_w_q;
    logic [7:0] stride_h_q;
    logic [7:0] stride_w_q;

    // Running Euclidean quotient/remainder for the current Kernel Tap:
    // kh_idx_q = req_kh_quot * stride_h_q + kh_rem_q
    // kw_idx_q = req_kw_quot * stride_w_q + req_kw_rem
    // Updated only when the corresponding Tap Index advances.
    logic [7:0] kh_quot_q;
    logic [7:0] kh_rem_q;
    logic [7:0] kw_quot_q;
    logic [7:0] kw_rem_q;

    logic [`NPU_C_BLOCK-1:0]
          ic_valid_mask_q;

    logic [`NPU_OC_PARALLEL-1:0]
          oc_valid_mask_q;

    logic ibuf_pp_q;
    logic wbuf_pp_q;

    // =========================================================================
    // Loop counters
    // =========================================================================

    logic [15:0] p_batch_idx_q;

    logic [`NPU_C_BLOCK_LOG2-1:0]
          ic_idx_q;

    logic [7:0] kh_idx_q;
    logic [7:0] kw_idx_q;

    // =========================================================================
    // Geometry calculation
    // =========================================================================

    logic [31:0] p_count_calc;
    logic [31:0] p_batch_count_calc;

    logic [31:0] p_linear_idx;

    integer p_lane;

    always_comb begin
        p_count_calc =
            {16'b0, p_tile_h} *
            {16'b0, p_tile_w};

        p_batch_count_calc =
            (p_count_calc + (`NPU_P_PARALLEL - 1))
            >> `NPU_P_PARALLEL_LOG2;
    end

    // =========================================================================
    // Request outputs
    // =========================================================================

    always_comb begin

        compute_start_ready = (state_q == SEQ_IDLE);

        busy = (state_q != SEQ_IDLE);

        req_valid = (state_q == SEQ_ISSUE);

        // Current request context.
        req_p_batch_idx = p_batch_idx_q;

        req_ic_idx = ic_idx_q;

        req_kh_idx = kh_idx_q;
        req_kw_idx = kw_idx_q;
        req_kh_quot = kh_quot_q;
        req_kw_quot = kw_quot_q;
        req_kw_rem = kw_rem_q;

        // IC validity for the current IC lane.
        req_ic_valid = ic_valid_mask_q[ic_idx_q];

        // OC validity is constant throughout this C_BLOCK execution.
        req_oc_valid_mask = oc_valid_mask_q;

        // Ping/Pong selection is latched at start.
        req_ibuf_pp = ibuf_pp_q;

        req_wbuf_pp = wbuf_pp_q;

        // ---------------------------------------------------------------------
        // P valid mask
        //
        // Global P index within the current P_TILE:
        //
        //   p_index = p_batch_idx * P_PARALLEL + p_lane
        //
        // A lane is valid when p_index < p_count.
        // ---------------------------------------------------------------------

        req_p_valid_mask = '0;

        p_linear_idx = 32'd0;

        for (
            p_lane = 0;
            p_lane < `NPU_P_PARALLEL;
            p_lane = p_lane + 1
        ) begin

            p_linear_idx =
                ($unsigned(p_batch_idx_q)
                 << `NPU_P_PARALLEL_LOG2)
                + p_lane;

            if (p_linear_idx < p_count_q) begin
                req_p_valid_mask[p_lane] = 1'b1;
            end
        end

        // ---------------------------------------------------------------------
        // Last request detection
        //
        // The final request corresponds to:
        //
        //   Last P_BATCH
        //   Last IC lane
        //   Last KH
        //   Last KW
        // ---------------------------------------------------------------------

        req_last =
            req_valid
            && (p_batch_idx_q == (num_p_batches_q - 16'd1))
            && (ic_idx_q == (`NPU_C_BLOCK - 1))
            && (kh_idx_q == (kernel_h_q - 8'd1))
            && (kw_idx_q == (kernel_w_q - 8'd1));

    end

    // =========================================================================
    // Sequencer state and counters
    // =========================================================================

    always_ff @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state_q <= SEQ_IDLE;

            p_count_q       <= 16'd0;
            num_p_batches_q <= 16'd0;

            kernel_h_q <= 8'd0;
            kernel_w_q <= 8'd0;
            stride_h_q <= 8'd0;
            stride_w_q <= 8'd0;
            kh_quot_q <= 8'd0;
            kh_rem_q <= 8'd0;
            kw_quot_q <= 8'd0;
            kw_rem_q <= 8'd0;

            ic_valid_mask_q <= '0;
            oc_valid_mask_q <= '0;

            ibuf_pp_q <= 1'b0;
            wbuf_pp_q <= 1'b0;

            p_batch_idx_q <= 16'd0;
            ic_idx_q      <= '0;
            kh_idx_q      <= 8'd0;
            kw_idx_q      <= 8'd0;

            compute_done <= 1'b0;

        end else begin

            // Default: compute_done is a one-cycle pulse.
            compute_done <= 1'b0;

            case (state_q)

                // =============================================================
                // IDLE
                // =============================================================

                SEQ_IDLE: begin

                    if (compute_start && compute_start_ready) begin

                        // Guard against zero-sized operations.
                        if (
                            (p_count_calc == 32'd0)
                            || (kernel_h == 8'd0)
                            || (kernel_w == 8'd0)
                        ) begin

                            compute_done <= 1'b1;

                        end else begin

                            // Latch operation geometry.
                            p_count_q <= p_count_calc[15:0];

                            num_p_batches_q <=
                                p_batch_count_calc[15:0];

                            kernel_h_q <= kernel_h;
                            kernel_w_q <= kernel_w;
                            stride_h_q <= stride_h;
                            stride_w_q <= stride_w;

                            // Tap zero has quotient=0 and remainder=0.
                            kh_quot_q <= 8'd0;
                            kh_rem_q <= 8'd0;
                            kw_quot_q <= 8'd0;
                            kw_rem_q <= 8'd0;

                            // Latch masks and buffer ownership.
                            ic_valid_mask_q <= ic_valid_mask;
                            oc_valid_mask_q <= oc_valid_mask;

                            ibuf_pp_q <= ibuf_compute_pp;
                            wbuf_pp_q <= wbuf_compute_pp;

                            // Initialize nested loops.
                            p_batch_idx_q <= 16'd0;
                            ic_idx_q      <= '0;
                            kh_idx_q      <= 8'd0;
                            kw_idx_q      <= 8'd0;

                            state_q <= SEQ_ISSUE;

                        end
                    end
                end

                // =============================================================
                // ISSUE
                //
                // The current request and all associated context remain stable
                // until req_valid && req_ready.
                // =============================================================

                SEQ_ISSUE: begin

                    if (req_valid && req_ready) begin

                        if (req_last) begin

                            // All request tokens have been accepted.
                            // Actual computation may still be in flight.
                            state_q <= SEQ_DRAIN;

                        end else if (
                            (kw_idx_q + 8'd1) < kernel_w_q
                        ) begin

                            // Advance KW and its quotient/remainder state.
                            kw_idx_q <= kw_idx_q + 8'd1;
                            if (stride_w_q != 8'd0) begin
                                if (({1'b0, kw_rem_q} + 9'd1)
                                    >= {1'b0, stride_w_q}) begin
                                    kw_quot_q <= kw_quot_q + 8'd1;
                                    kw_rem_q  <= 8'd0;
                                end else begin
                                    kw_rem_q <= kw_rem_q + 8'd1;
                                end
                            end

                        end else begin

                            // KW wraps: its tap quotient/remainder return to zero.
                            kw_idx_q <= 8'd0;
                            kw_quot_q <= 8'd0;
                            kw_rem_q  <= 8'd0;

                            if (
                                (kh_idx_q + 8'd1) < kernel_h_q
                            ) begin

                                // Advance KH and its quotient/remainder state.
                                kh_idx_q <= kh_idx_q + 8'd1;
                                if (stride_h_q != 8'd0) begin
                                    if (({1'b0, kh_rem_q} + 9'd1)
                                        >= {1'b0, stride_h_q}) begin
                                        kh_quot_q <= kh_quot_q + 8'd1;
                                        kh_rem_q  <= 8'd0;
                                    end else begin
                                        kh_rem_q <= kh_rem_q + 8'd1;
                                    end
                                end

                            end else begin

                                // KH wraps: its tap quotient/remainder return to zero.
                                kh_idx_q <= 8'd0;
                                kh_quot_q <= 8'd0;
                                kh_rem_q  <= 8'd0;

                                if (
                                    ic_idx_q < (`NPU_C_BLOCK - 1)
                                ) begin

                                    // Advance IC.
                                    ic_idx_q <= ic_idx_q + 1'b1;

                                end else begin

                                    // IC wraps.
                                    ic_idx_q <= '0;

                                    // Advance P_BATCH.
                                    p_batch_idx_q <=
                                        p_batch_idx_q + 1'b1;

                                end
                            end
                        end
                    end
                end

                // =============================================================
                // DRAIN
                //
                // Request exhaustion is NOT compute completion.
                // Wait until the final request retires from C3.
                // =============================================================

                SEQ_DRAIN: begin

                    if (c3_valid && c3_last) begin

                        compute_done <= 1'b1;

                        state_q <= SEQ_IDLE;

                    end
                end

                // =============================================================
                // Recovery
                // =============================================================

                default: begin

                    state_q <= SEQ_IDLE;

                end

            endcase
        end
    end

endmodule
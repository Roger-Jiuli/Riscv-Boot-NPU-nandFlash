`include "../npu_defs.svh"

// ============================================================================
// Module: requant_unit
//
// Purpose
//   Convert the final INT32 convolution PSUM for one spatial position into
//   eight signed INT8 output values, then write those eight bytes as one
//   64-bit OBUF entry.
//
// One PP_RUN cycle processes exactly:
//   1 spatial position P x 8 output-channel lanes (OC0..OC7)
//
// The unit scans P itself. It does not ask the Controller to issue one request
// per P. The Controller starts the whole P_TILE by holding postprocess_start
// high while MAIN_POSTPROCESS is active.
//
// Architectural mapping
//   post_p_idx_q[4:3] -> one of the four PSUM batches inside every PE
//   post_p_idx_q[2:0] -> one of the eight PE rows (P lanes)
//
// OBUF byte layout
//   obuf_wdata[ 7: 0] = OC0
//   obuf_wdata[15: 8] = OC1
//   ...
//   obuf_wdata[63:56] = OC7
//
// Completion contract
//   postprocess_done is asserted in the same cycle as the final obuf_we.
//   At the rising edge ending that cycle, the final OBUF entry is written and
//   the Controller can leave MAIN_POSTPROCESS.
//
// Important stability requirement
//   current_p_tile_h/w are sampled when the operation starts.
//   postprocess_obuf_bank, oc_valid_mask, run_requant_mul, run_requant_shift,
//   post_psum and bias_data must remain valid/stable for each active PP cycle.
//   In the current Controller architecture, the tile context remains unchanged
//   throughout MAIN_POSTPROCESS.
// ============================================================================

module requant_unit (
    input  logic clk,
    input  logic rst_n,

    // Controller starts postprocessing for the current P_TILE.
    // This is a held-level request, not a one-cycle pulse.
    input  logic        postprocess_start,
    output logic        postprocess_done,

    // OBUF bank assigned to this P_TILE by the Controller.
    input  logic        postprocess_obuf_bank,

    // Spatial dimensions of the current P_TILE.
    // Legal P_TILE dimensions must satisfy:
    //   1 <= current_p_tile_h * current_p_tile_w <= 32
    input  logic [15:0] current_p_tile_h,
    input  logic [15:0] current_p_tile_w,

    // Bit oc_valid_mask[oc] is 1 when that lane maps to a real output channel.
    // Invalid OC lanes are written as zero into OBUF.
    input  logic [`NPU_OC_PARALLEL-1:0] oc_valid_mask,

    // Fixed-point requantization parameters for this OC_TILE.
    input  logic signed [31:0] run_requant_mul,
    input  logic        [5:0]  run_requant_shift,

    // PE Array read selector:
    //   batch index chooses psum[0..3] inside every PE;
    //   lane chooses PE row 0..7.
    output logic [1:0] post_p_batch_idx,
    output logic [2:0] post_p_lane,

    // Eight INT32 PSUM values for the selected P, one per OC lane.
    input  logic signed [31:0] post_psum [0:`NPU_OC_PARALLEL-1],

    // Eight INT32 Bias values for the current OC_TILE.
    // Bias is resident in the Bias Buffer and is read in parallel.
    input  logic signed [31:0] bias_data [0:`NPU_OC_PARALLEL-1],

    // OBUF write port: one 64-bit entry for each valid spatial P.
    output logic        obuf_we,
    output logic        obuf_wbank,
    output logic [4:0]  obuf_waddr,
    output logic [63:0] obuf_wdata
);

    // ------------------------------------------------------------------------
    // Single-lane arithmetic function
    //
    // The same operation is applied independently to each valid OC lane.
    // All intermediate values are local to this automatic function call, so
    // no temporary arithmetic variable is shared between the eight lanes.
    //
    // Exact mathematical contract:
    //   x = PSUM + Bias
    //   m = x * REQUANT_MUL
    //   q = Round(m / 2^REQUANT_SHIFT)
    //   output = saturate(q, -128, 127)
    //
    // Rounding:
    //   round to nearest; exact half-way cases round away from zero.
    //   Examples: +6.25 -> +6, +6.50 -> +7,
    //             -6.25 -> -6, -6.50 -> -7.
    //
    // To make negative rounding symmetric, round the magnitude and restore
    // the sign instead of adding a positive offset directly to a negative
    // two's-complement number.
    //
    // Widths:
    //   signed INT32 + signed INT32 -> signed 33-bit sum
    //   signed 33-bit sum * signed INT32 multiplier -> signed 65-bit product
    //   rounding and shifting remain 65-bit signed operations
    //   only the final result is saturated to signed INT8
    // ------------------------------------------------------------------------
    function automatic logic signed [7:0] requant_one (
        input logic signed [31:0] psum,
        input logic signed [31:0] bias,
        input logic signed [31:0] requant_mul,
        input logic        [5:0]  requant_shift
    );
        logic signed [32:0] sum_wide;
        logic signed [64:0] product_wide;
        logic signed [64:0] shifted_base;
        logic [64:0] discarded_mask;
        logic guard_bit;
        logic sticky_bit;
        logic round_inc;
        begin
            sum_wide = $signed({psum[31], psum})
                     + $signed({bias[31], bias});
            product_wide = $signed(sum_wide) * $signed(requant_mul);

            // V8: round-to-nearest, ties-away-from-zero using bits discarded
            // by arithmetic right shift; no wide abs, negation or rounding adder.
            shifted_base = product_wide >>> requant_shift;
            guard_bit = 1'b0;
            sticky_bit = 1'b0;
            discarded_mask = 65'd0;
            if (requant_shift != 0) begin
                guard_bit = product_wide[requant_shift - 6'd1];
                discarded_mask = (65'd1 <<< (requant_shift - 6'd1)) - 65'd1;
                sticky_bit = |(product_wide & discarded_mask);
            end
            round_inc = guard_bit && (!product_wide[64] || sticky_bit);

            // Saturate the floor result BEFORE adding a one-bit rounding
            // increment. This is exactly equivalent to saturating (base+inc):
            // a base below -128 cannot become greater than -128 by adding 1,
            // and a base >=127 cannot become a value below 127.
            // Consequently the final adder needs only eight bits.
            if (shifted_base >= 65'sd127)
                requant_one = 8'sd127;
            else if (shifted_base < -65'sd128)
                requant_one = -8'sd128;
            else
                requant_one = $signed(shifted_base[7:0]) + $signed({7'b0,round_inc});
        end
    endfunction


    // ------------------------------------------------------------------------
    // Postprocess control state
    //
    // PP_IDLE:
    //   Wait for the Controller's held-level start request.
    //   On acceptance, latch the number of spatial positions and start at P0.
    //
    // PP_RUN:
    //   Write one P entry per cycle. The current P index also selects the
    //   PSUM values being read from the PE Array.
    //   The final P is still written during the cycle in which done is high.
    // ------------------------------------------------------------------------
    typedef enum logic {
        PP_IDLE,
        PP_RUN
    } pp_state_t;

    pp_state_t state_q;

    logic [31:0] p_count_full;
    logic [5:0]  p_count_q;
    logic [5:0]  post_p_idx_q;

    logic signed [7:0] quantized_data [0:`NPU_OC_PARALLEL-1];

    // Use explicit 32-bit operands for the dimension product. Legal tiles
    // contain no more than 32 positions, so the latched six-bit count can
    // represent every legal value, including 32.
    always_comb begin
        p_count_full =
            {16'd0, current_p_tile_h}
          * {16'd0, current_p_tile_w};
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            p_count_q    <= 6'd0;
            post_p_idx_q <= 6'd0;
            state_q      <= PP_IDLE;
        end else begin
            case (state_q)
                PP_IDLE: begin
                    // Keep the visible selector at P0 while idle.
                    post_p_idx_q <= 6'd0;

                    if (postprocess_start) begin
                        p_count_q <= p_count_full[5:0];

                        // A legal P_TILE must contain at least one P.
                        // The simulation checks below flag zero or oversized
                        // tiles; normal Controller operation never supplies
                        // either case.
                        if (p_count_full != 0)
                            state_q <= PP_RUN;
                    end
                end

                PP_RUN: begin
                    if ((post_p_idx_q + 6'd1) >= p_count_q) begin
                        // This edge commits the final OBUF entry. The
                        // combinational postprocess_done was high throughout
                        // the cycle leading up to this edge.
                        post_p_idx_q <= 6'd0;
                        state_q      <= PP_IDLE;
                    end else begin
                        post_p_idx_q <= post_p_idx_q + 6'd1;
                    end
                end

                default: begin
                    state_q      <= PP_IDLE;
                    post_p_idx_q <= 6'd0;
                    p_count_q    <= 6'd0;
                end
            endcase
        end
    end


    // ------------------------------------------------------------------------
    // Map the flattened spatial index to the PE Array's local PSUM registers.
    //
    // Each PE row stores four independent PSUM accumulators:
    //   P0..P7   use psum batch 0
    //   P8..P15  use psum batch 1
    //   P16..P23 use psum batch 2
    //   P24..P31 use psum batch 3
    //
    // Therefore:
    //   batch = floor(P / 8) = P >> 3
    //   lane  = P mod 8     = P[2:0]
    // ------------------------------------------------------------------------
    always_comb begin
        post_p_batch_idx = post_p_idx_q[4:3];
        post_p_lane      = post_p_idx_q[2:0];
    end


    // ------------------------------------------------------------------------
    // Eight independent OC lanes.
    //
    // post_psum[oc] and bias_data[oc] belong to the same global output-channel
    // lane. Invalid OC lanes are forced to zero, not requantized.
    // ------------------------------------------------------------------------
    always_comb begin
        for (int oc = 0; oc < `NPU_OC_PARALLEL; oc = oc + 1) begin
            if (oc_valid_mask[oc]) begin
                quantized_data[oc] = requant_one(
                    post_psum[oc],
                    bias_data[oc],
                    run_requant_mul,
                    run_requant_shift
                );
            end else begin
                quantized_data[oc] = 8'sd0;
            end
        end
    end


    // ------------------------------------------------------------------------
    // OBUF write interface.
    //
    // The OBUF address is the flattened P index. Each P consumes exactly one
    // 64-bit entry even when the final OC_TILE has invalid lanes; those bytes
    // are zero here, and Output Store later uses wstrb to avoid writing invalid
    // output-channel bytes to DSRAM.
    //
    // obuf_we is high for every PP_RUN cycle, including the final P.
    // ------------------------------------------------------------------------
    always_comb begin
        obuf_we    = (state_q == PP_RUN);
        obuf_wbank = postprocess_obuf_bank;
        obuf_waddr = post_p_idx_q[4:0];

        obuf_wdata = {
            quantized_data[7],
            quantized_data[6],
            quantized_data[5],
            quantized_data[4],
            quantized_data[3],
            quantized_data[2],
            quantized_data[1],
            quantized_data[0]
        };
    end


    // ------------------------------------------------------------------------
    // Completion is tied to the actual final OBUF write cycle, not merely to
    // the index reaching a terminal value.
    //
    // Since obuf_we is also high in PP_RUN, this means:
    //   postprocess_done -> obuf_we && (obuf_waddr == p_count_q - 1)
    //
    // At the rising edge ending this cycle, the OBUF accepts the final entry
    // and the Controller observes done and leaves MAIN_POSTPROCESS.
    // ------------------------------------------------------------------------
    always_comb begin
        postprocess_done = 1'b0;

        if ((state_q == PP_RUN)
            && ((post_p_idx_q + 6'd1) >= p_count_q)) begin
            postprocess_done = 1'b1;
        end
    end


`ifndef SYNTHESIS
    // ------------------------------------------------------------------------
    // Simulation-only contract checks. These do not alter synthesized logic.
    // ------------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (rst_n && (state_q == PP_IDLE) && postprocess_start) begin
            if (p_count_full == 0) begin
                $error("requant_unit: P_TILE must contain at least one P");
            end

            if (p_count_full > 32) begin
                $error(
                    "requant_unit: P_TILE contains more than 32 positions"
                );
            end
        end

        if (rst_n && (state_q == PP_RUN) && (p_count_q == 0)) begin
            $error("requant_unit: PP_RUN entered with zero p_count");
        end

        if (rst_n && postprocess_done && !obuf_we) begin
            $error(
                "requant_unit: postprocess_done must coincide with OBUF write"
            );
        end
    end
`endif

endmodule

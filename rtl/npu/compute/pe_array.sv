`include "../npu_defs.svh"

// ============================================================
// NPU PE Array - Compute Pipeline C3
//
// Architecture:
//   8 P lanes x 8 OC lanes = 64 PEs
//
// Input broadcast:
//   c2_input[p] -> all 8 PEs in row p
//
// Weight broadcast:
//   c2_weight[oc] -> all 8 PEs in column oc
//
// Each PE contains four INT32 PSUM registers.
//
// Total PSUM storage:
//   64 PEs x 4 registers x 32 bits = 8192 bits
//
// C3 consumes the registered C2 operands directly.
//
// One valid C2 token can update up to 64 PSUM registers
// at the next rising edge.
// ============================================================

module pe_array (
    input  logic clk,
    input  logic rst_n,

    // ========================================================
    // 1. PSUM Clear
    //
    // Assert once at the start of each new P_TILE.
    // Do not clear between C_BLOCKs of the same P_TILE.
    // ========================================================

    input logic psum_clear,

    // ========================================================
    // 2. C2 -> C3 Operands
    // ========================================================

    input logic signed [7:0] c2_input  [0:7],
    input logic signed [7:0] c2_weight [0:7],

    // ========================================================
    // 3. C2 -> C3 Context
    // ========================================================

    input logic c2_valid,

    input logic [1:0] c2_p_batch_idx,

    input logic [`NPU_P_PARALLEL-1:0]   c2_p_valid_mask,
    input logic                       c2_ic_valid,
    input logic [`NPU_OC_PARALLEL-1:0] c2_oc_valid_mask,

    input logic c2_last,

    // ========================================================
    // 4. C3 Commit Information
    //
    // c3_commit_valid:
    //   A valid C2 token has committed at the C3 clock edge.
    //
    // c3_last_commit:
    //   The final Compute token has committed.
    //
    // These are registered pulses, visible after the MAC
    // registers have been updated at the same clock edge.
    // ========================================================

    output logic c3_commit_valid,
    output logic c3_last_commit,

    // ========================================================
    // 5. Postprocess PSUM Read
    //
    // Postprocess handles one P position x 8 OC per cycle.
    //
    // post_p_batch_idx selects one of four PSUM registers.
    // post_p_lane selects one of eight PE rows.
    //
    // post_psum[oc] contains the selected P's INT32 result
    // for output channel lane oc.
    // ========================================================

    input  logic [2:0] post_p_lane,
    input  logic [1:0] post_p_batch_idx,

    output logic signed [31:0] post_psum [0:7]
);

    // ========================================================
    // 6. MAC Enable Matrix
    //
    // Each PE has its own MAC enable.
    //
    // MAC_EN[p][oc] =
    //     c2_valid
    //   & c2_p_valid_mask[p]
    //   & c2_ic_valid
    //   & c2_oc_valid_mask[oc]
    //
    // psum_clear has priority over MAC in each PE.
    // ========================================================

    logic mac_en [0:7][0:7];

    generate
        for (genvar p = 0; p < `NPU_P_PARALLEL; p++) begin : g_mac_row

            for (genvar oc = 0; oc < `NPU_OC_PARALLEL; oc++) begin : g_mac_col

                assign mac_en[p][oc] =
                    c2_valid
                    && c2_p_valid_mask[p]
                    && c2_ic_valid
                    && c2_oc_valid_mask[oc];

            end
        end
    endgenerate


    // V9-P1: isolate operands at broadcast entry, not inside 64 PEs.
    // Each input lane feeds one PE row, each weight lane feeds one PE column.
    // For an enabled MAC, both corresponding lane enables are true, hence
    // the multiplier receives exactly the same operands as in V8.
    // For a disabled MAC, at least one multiplier operand is zero.
    logic signed [7:0] pe_input_iso [0:7];
    logic signed [7:0] pe_weight_iso [0:7];
    logic c2_mac_phase;
    assign c2_mac_phase = c2_valid && c2_ic_valid;

    generate
        for (genvar p_iso = 0; p_iso < `NPU_P_PARALLEL; p_iso++) begin : g_iso_input
            assign pe_input_iso[p_iso] =
                (c2_mac_phase && c2_p_valid_mask[p_iso]) ? c2_input[p_iso] : 8'sd0;
        end
        for (genvar oc_iso = 0; oc_iso < `NPU_OC_PARALLEL; oc_iso++) begin : g_iso_weight
            assign pe_weight_iso[oc_iso] =
                (c2_mac_phase && c2_oc_valid_mask[oc_iso]) ? c2_weight[oc_iso] : 8'sd0;
        end
    endgenerate

    // ========================================================
    // 7. PE Array
    //
    // Each PE:
    //   - receives one Input lane
    //   - receives one Weight lane
    //   - receives the current P_BATCH index
    //   - owns four local INT32 PSUM registers
    //
    // PE[p][oc] accumulates:
    //
    //   input[p] * weight[oc]
    //
    // into:
    //
    //   PE[p][oc].psum[p_batch_idx]
    // ========================================================

    logic signed [31:0] pe_psum [0:7][0:7];

    generate
        for (genvar p = 0; p < `NPU_P_PARALLEL; p++) begin : g_pe_row

            for (genvar oc = 0; oc < `NPU_OC_PARALLEL; oc++) begin : g_pe_col

                pe u_pe (
                    .clk              (clk),
                    .rst_n            (rst_n),

                    .psum_clear       (psum_clear),

                    .mac_en           (mac_en[p][oc]),
                    .p_batch_idx      (c2_p_batch_idx),

                    .input_data       (pe_input_iso[p]),
                    .weight_data      (pe_weight_iso[oc]),

                    .post_p_batch_idx (post_p_batch_idx),
                    .post_psum        (pe_psum[p][oc])
                );

            end
        end
    endgenerate


    // ========================================================
    // 8. Postprocess PSUM Selection
    //
    // The selected physical PE row corresponds to one
    // logical P lane.
    //
    // All eight OC results are returned together.
    //
    // post_psum[0] = PE[post_p_lane][0].psum[batch]
    // post_psum[1] = PE[post_p_lane][1].psum[batch]
    // ...
    // post_psum[7] = PE[post_p_lane][7].psum[batch]
    //
    // This is a combinational 8:1 selection for each OC.
    // ========================================================

    always_comb begin
        for (int oc = 0; oc < `NPU_OC_PARALLEL; oc++) begin

            post_psum[oc] =
                pe_psum[post_p_lane][oc];

        end
    end


    // ========================================================
    // 9. C3 Commit Tracking
    //
    // C2 operands and context are registered before C3.
    //
    // At the rising edge:
    //   - All enabled PEs update their PSUM registers.
    //   - c3_commit_valid registers the consumed token.
    //   - c3_last_commit registers the last-token flag.
    //
    // Therefore, c3_last_commit is asserted only after the
    // final token has reached the actual MAC commit edge.
    //
    // psum_clear and c2_valid must not overlap.
    // ========================================================

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin

            c3_commit_valid <= 1'b0;
            c3_last_commit  <= 1'b0;

        end else begin

            c3_commit_valid <= c2_valid && !psum_clear;

            c3_last_commit <=
                c2_valid
                && c2_last
                && !psum_clear;

        end
    end

endmodule
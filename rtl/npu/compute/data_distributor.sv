`include "../npu_defs.svh"

// ============================================================
// NPU Compute Pipeline - C2: Data Distributor
//
// Inputs:
//   IBUF: 8 physical banks x 32-bit
//   WBUF: 8 OC banks x 8-bit
//
// Operations:
//   1. Reorder IBUF physical banks into logical P lanes.
//   2. Select the current INT8 channel from each 32-bit word.
//   3. Register 8 Input operands and 8 Weight operands.
//   4. Forward the matching MAC context to C3.
//
// No address generation, SRAM access, or MAC operation.
// ============================================================

module data_distributor (
    input  logic clk,
    input  logic rst_n,

    // ========================================================
    // C1 -> C2: Synchronous SRAM Read Data
    // ========================================================
    input  logic [31:0] c1_ibuf_data [0:7],
    input  logic [7:0]  c1_wbuf_data [0:7],

    // ========================================================
    // C1 -> C2: Aligned Context
    // ========================================================
    input  logic c1_valid,

    // Logical P lane -> physical IBUF bank
    input  logic [2:0] c1_lane_to_bank [0:7],

    input  logic [2:0] c1_ic_idx,
    input  logic [1:0] c1_p_batch_idx,

    input  logic [`NPU_P_PARALLEL-1:0]   c1_p_valid_mask,
    input  logic                       c1_ic_valid,
    input  logic [`NPU_OC_PARALLEL-1:0] c1_oc_valid_mask,

    input  logic c1_last,

    // ========================================================
    // C2 -> C3: Registered Operands
    //
    // Input[p] is broadcast to PE row p.
    // Weight[oc] is broadcast to PE column oc.
    // ========================================================
    output logic signed [7:0] c2_input  [0:7],
    output logic signed [7:0] c2_weight [0:7],

    // ========================================================
    // C2 -> C3: Registered Context
    // ========================================================
    output logic c2_valid,

    output logic [1:0] c2_p_batch_idx,

    output logic [`NPU_P_PARALLEL-1:0]   c2_p_valid_mask,
    output logic                       c2_ic_valid,
    output logic [`NPU_OC_PARALLEL-1:0] c2_oc_valid_mask,

    output logic c2_last
);

    // ========================================================
    // 1. IBUF Bank Reorder
    //
    // C1 returns data in physical-bank order:
    //
    //   Bank0, Bank1, ... Bank7
    //
    // PE Array requires data in logical-P order:
    //
    //   P0, P1, ... P7
    //
    // C0 already generated lane_to_bank.
    // C2 only uses that mapping; it never recalculates it.
    // ========================================================

    logic [31:0] input_word [0:7];

    always_comb begin
        for (int p = 0; p < `NPU_P_PARALLEL; p++) begin
            input_word[p] = c1_ibuf_data[c1_lane_to_bank[p]];
        end
    end


    // ========================================================
    // 2. INT8 Byte Select
    //
    // One physical IBUF word contains four INT8 channels.
    //
    // C0 used ic_idx[2] to select the physical half:
    //
    //   ic_idx[2] = 0 -> IC0..IC3
    //   ic_idx[2] = 1 -> IC4..IC7
    //
    // C2 uses ic_idx[1:0] to select one byte:
    //
    //   00 -> bits [7:0]
    //   01 -> bits [15:8]
    //   10 -> bits [23:16]
    //   11 -> bits [31:24]
    // ========================================================

    logic signed [7:0] selected_input [0:7];

    always_comb begin
        for (int p = 0; p < `NPU_P_PARALLEL; p++) begin
            selected_input[p] =
                $signed(input_word[p][8*c1_ic_idx[1:0] +: 8]);
        end
    end


    // ========================================================
    // 3. C2 Pipeline Register
    //
    // At the rising edge:
    //   - Capture reordered INT8 inputs.
    //   - Capture the eight INT8 weights.
    //   - Capture the matching request context.
    //
    // After the edge, C3 receives one complete MAC token.
    // ========================================================

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            c2_valid         <= 1'b0;

            c2_p_batch_idx   <= 2'd0;
            c2_p_valid_mask  <= '0;
            c2_ic_valid      <= 1'b0;
            c2_oc_valid_mask <= '0;

            c2_last          <= 1'b0;

            for (int p = 0; p < `NPU_P_PARALLEL; p++) begin
                c2_input[p] <= 8'sd0;
            end

            for (int oc = 0; oc < `NPU_OC_PARALLEL; oc++) begin
                c2_weight[oc] <= 8'sd0;
            end

        end else begin
            c2_valid <= c1_valid;

            if (c1_valid) begin

                // Operand registers
                for (int p = 0; p < `NPU_P_PARALLEL; p++) begin
                    c2_input[p] <= selected_input[p];
                end

                for (int oc = 0; oc < `NPU_OC_PARALLEL; oc++) begin
                    c2_weight[oc] <= $signed(c1_wbuf_data[oc]);
                end

                // Context registers
                c2_p_batch_idx   <= c1_p_batch_idx;
                c2_p_valid_mask  <= c1_p_valid_mask;
                c2_ic_valid      <= c1_ic_valid;
                c2_oc_valid_mask <= c1_oc_valid_mask;

                c2_last       <= c1_last;

            end else begin
                // Bubble: no valid MAC operation in C3.
                c2_last       <= 1'b0;
            end
        end
    end

endmodule
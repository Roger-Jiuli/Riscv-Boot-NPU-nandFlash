`include "../npu_defs.svh"

// ============================================================
// NPU Compute Pipeline - C1
//
// C1 responsibilities:
//   1. Pass the registered C0 read request to IBUF/WBUF.
//   2. Delay the C0 context by one clock cycle.
//   3. Align the context with synchronous SRAM read data.
//
// IBUF/WBUF are instantiated in npu_top, not here.
//
// Timing:
//   E0: C0 registers address and context for R0.
//   E1: SRAM registers R0 data; C1 registers R0 context.
//   E2: C2 consumes R0 data and context.
//
// No additional data register is inserted in C1.
// ============================================================

module compute_c1 (
    input  logic clk,
    input  logic rst_n,

    // ========================================================
    // C0 -> C1: Read Request
    // ========================================================
    input  logic       c0_valid,
    input  logic       c0_ibuf_pp,
    input  logic       c0_wbuf_pp,

    input  logic [5:0] c0_ibuf_raddr [0:7],
    input  logic [7:0] c0_wbuf_raddr,

    // ========================================================
    // C0 -> C1: Context
    // ========================================================
    input  logic [2:0] c0_lane_to_bank [0:7],

    input  logic [2:0] c0_ic_idx,
    input  logic [1:0] c0_p_batch_idx,

    input  logic [`NPU_P_PARALLEL-1:0]   c0_p_valid_mask,
    input  logic                       c0_ic_valid,
    input  logic [`NPU_OC_PARALLEL-1:0] c0_oc_valid_mask,

    input  logic c0_last,

    // ========================================================
    // C1 -> IBUF/WBUF: Synchronous Read Request
    //
    // Pure combinational forwarding from C0.
    // The buffers sample these signals at the next rising edge.
    // ========================================================
    output logic       ibuf_rd_en,
    output logic       ibuf_rd_pp,
    output logic [5:0] ibuf_rd_addr [0:7],

    output logic       wbuf_rd_en,
    output logic       wbuf_rd_pp,
    output logic [7:0] wbuf_rd_addr,

    // ========================================================
    // IBUF/WBUF -> C1: Synchronous Read Results
    //
    // These are already registered inside the buffers.
    // ========================================================
    input  logic [31:0] ibuf_rd_data [0:7],
    input  logic [7:0]  wbuf_rd_data [0:7],

    input  logic ibuf_rd_valid,
    input  logic wbuf_rd_valid,

    // ========================================================
    // C1 -> C2: Aligned Data
    //
    // No additional data registers.
    // ========================================================
    output logic [31:0] c1_ibuf_data [0:7],
    output logic [7:0]  c1_wbuf_data [0:7],

    // ========================================================
    // C1 -> C2: Aligned Context
    // ========================================================
    output logic c1_valid,

    output logic [2:0] c1_lane_to_bank [0:7],

    output logic [2:0] c1_ic_idx,
    output logic [1:0] c1_p_batch_idx,

    output logic [`NPU_P_PARALLEL-1:0]   c1_p_valid_mask,
    output logic                       c1_ic_valid,
    output logic [`NPU_OC_PARALLEL-1:0] c1_oc_valid_mask,

    output logic c1_last
);

    // ========================================================
    // 1. C0 Read Request -> Buffer Read Ports
    //
    // Buffers sample these registered C0 signals at the
    // same rising edge when C1 samples the corresponding
    // context.
    // ========================================================

    assign ibuf_rd_en   = c0_valid;
    assign ibuf_rd_pp   = c0_ibuf_pp;

    assign wbuf_rd_en   = c0_valid;
    assign wbuf_rd_pp   = c0_wbuf_pp;
    assign wbuf_rd_addr = c0_wbuf_raddr;

    generate
        for (genvar b = 0; b < `NPU_P_PARALLEL; b++) begin : g_read_ports
            assign ibuf_rd_addr[b] = c0_ibuf_raddr[b];
        end
    endgenerate


    // ========================================================
    // 2. SRAM Read Data -> C2
    //
    // Both data buses are already registered at the SRAM
    // outputs. Do not register them again here.
    // ========================================================

    generate
        for (genvar b = 0; b < `NPU_P_PARALLEL; b++) begin : g_ibuf_data
            assign c1_ibuf_data[b] = ibuf_rd_data[b];
        end

        for (genvar b = 0; b < `NPU_OC_PARALLEL; b++) begin : g_wbuf_data
            assign c1_wbuf_data[b] = wbuf_rd_data[b];
        end
    endgenerate


    // ========================================================
    // 3. C1 Context Pipeline
    //
    // At edge E:
    //   IBUF/WBUF register the read data for C0 request R.
    //   This block registers the context for the same R.
    //
    // After E, C1 data and context refer to R.
    // ========================================================

    logic c1_token_valid_q;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            c1_token_valid_q <= 1'b0;

            c1_ic_idx        <= '0;
            c1_p_batch_idx   <= '0;

            c1_p_valid_mask  <= '0;
            c1_ic_valid      <= 1'b0;
            c1_oc_valid_mask <= '0;

            c1_last          <= 1'b0;

            for (int b = 0; b < `NPU_P_PARALLEL; b++) begin
                c1_lane_to_bank[b] <= '0;
            end

        end else begin
            c1_token_valid_q <= c0_valid;

            if (c0_valid) begin
                c1_ic_idx        <= c0_ic_idx;
                c1_p_batch_idx   <= c0_p_batch_idx;

                c1_p_valid_mask  <= c0_p_valid_mask;
                c1_ic_valid      <= c0_ic_valid;
                c1_oc_valid_mask <= c0_oc_valid_mask;

                c1_last       <= c0_last;

                for (int b = 0; b < `NPU_P_PARALLEL; b++) begin
                    c1_lane_to_bank[b] <= c0_lane_to_bank[b];
                end

            end else begin
                c1_last       <= 1'b0;
            end
        end
    end


    // ========================================================
    // 4. C1 Valid
    //
    // A valid C1 token requires:
    //   - Valid C0 request sampled by C1
    //   - Valid synchronous IBUF read
    //   - Valid synchronous WBUF read
    // ========================================================

    assign c1_valid =
        c1_token_valid_q
        && ibuf_rd_valid
        && wbuf_rd_valid;

endmodule
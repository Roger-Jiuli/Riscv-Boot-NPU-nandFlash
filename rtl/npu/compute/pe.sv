`include "../npu_defs.svh"

// ============================================================
// NPU Processing Element
//
// One PE handles one (P lane, OC lane) pair.
//
// Registers:
//   psum[0] : P_BATCH 0
//   psum[1] : P_BATCH 1
//   psum[2] : P_BATCH 2
//   psum[3] : P_BATCH 3
//
// Each PSUM is signed INT32.
//
// MAC:
//   psum[p_batch_idx] += input_data * weight_data
//
// The multiplication and accumulation complete at one
// rising clock edge. No additional pipeline register.
// ============================================================

module pe (
    input  logic clk,
    input  logic rst_n,

    // Clear all four PSUM registers at the start of P_TILE.
    input  logic psum_clear,

    // MAC interface
    input  logic mac_en,
    input  logic [1:0] p_batch_idx,

    input  logic signed [7:0] input_data,
    input  logic signed [7:0] weight_data,

    // Postprocess read interface
    input  logic [1:0] post_p_batch_idx,
    output logic signed [31:0] post_psum
);

    // ========================================================
    // 1. Four Local PSUM Registers
    // ========================================================

    logic signed [31:0] psum [0:3];


    // ========================================================
    // 2. Signed INT8 Multiplication
    //
    // INT8 x INT8 produces a signed 16-bit result.
    //
    // Sign-extend the product to 32 bits before accumulation.
    // ========================================================

    logic signed [15:0] product;
    logic signed [31:0] product_ext;

    assign product = input_data * weight_data;

    assign product_ext = {
        {16{product[15]}},
        product
    };


    // ========================================================
    // 3. PSUM Clear and MAC Accumulation
    //
    // Priority:
    //   1. Reset
    //   2. PSUM Clear
    //   3. MAC
    //
    // One MAC updates exactly one of the four PSUM registers.
    //
    // Consecutive MAC operations may target the same register.
    // The next cycle reads the previously updated PSUM.
    //
    // INT32 accumulation uses two's-complement wraparound.
    // ========================================================

    // V8: explicitly express one 32-bit accumulator shared among the four
    // PSUM contexts. A 4:1 read mux selects feedback; one combinational
    // 32-bit adder feeds four individually enabled registers. This is an RTL
    // structural hint, NOT a claim DC failed to share the V7 expression.
    logic signed [31:0] selected_psum;
    logic signed [31:0] mac_result;
    // Ignore the feedback mux during idle and PSUM clear.
    // The active MAC feedback remains identical to the V8 implementation.
    assign selected_psum = (mac_en && !psum_clear)
                         ? psum[p_batch_idx] : 32'sd0;
    assign mac_result = selected_psum + product_ext;

    // V9-P2: Four independently gated 32-bit PSUM banks.
    // Each bank clock toggles only for a clear or a selected valid MAC.
    // The low-level enable latch makes changes during clk=1 harmless.
    // Physical clock-gating mapping, CTS, and STA require signoff.
    wire [3:0] psum_bank_en;
    wire [3:0] psum_bank_clk;

    generate
        for (genvar bank = 0; bank < 4; bank++) begin : g_psum_clock_gating
            assign psum_bank_en[bank] =
                psum_clear || (mac_en && (p_batch_idx == bank[1:0]));

            npu_pe_latch_clock_gate u_clock_gate (
                .clk_in  (clk),
                .enable  (psum_bank_en[bank]),
                .clk_out (psum_bank_clk[bank])
            );

            always_ff @(posedge psum_bank_clk[bank] or negedge rst_n) begin
                if (!rst_n)
                    psum[bank] <= 32'sd0;
                else if (psum_clear)
                    psum[bank] <= 32'sd0;
                else
                    psum[bank] <= mac_result;
            end
        end
    endgenerate


    // ========================================================
    // 4. Postprocess PSUM Read
    //
    // Combinational read from local registers.
    //
    // Postprocess runs only after the Compute pipeline has
    // drained, so MAC and Postprocess do not access the same
    // P_TILE concurrently.
    // ========================================================

    assign post_psum = psum[post_p_batch_idx];

endmodule

// Glitch-free positive-edge clock gate model.
// The enable is captured while clk_in is low and held while high.
// This RTL is a functional clock-gating prototype. The mapped gate
// must be checked for clock-gating timing and physical CTS support.
module npu_pe_latch_clock_gate (
    input  logic clk_in,
    input  logic enable,
    output wire  clk_out
);
    logic enable_latched;

    always_latch begin
        if (!clk_in)
            enable_latched = enable;
    end

    assign clk_out = clk_in & enable_latched;
endmodule

// ============================================================
// NPU Weight Buffer
//
// Structure:
//   Ping / Pong
//     × 8 OC banks
//     × 256 rows
//     × 8 bits
//
// Capacity:
//   2 sets × 8 banks × 256 × 8 bits = 4 KiB
//
// Physical bank identity:
//   Bank 0 -> OC lane 0
//   Bank 1 -> OC lane 1
//   ...
//   Bank 7 -> OC lane 7
//
// All eight banks share the same row address for one
// Compute Step.
//
// WBUF row mapping and residency-slot calculation are
// performed by npu_addr_gen, not by this module.
// ============================================================

module weight_buffer (
    input logic clk,
    input logic rst_n,

    // ========================================================
    // Load Write Port
    //
    // One common row address for all OC banks.
    //
    // wr_bank_we[b] = 1:
    //   Write wr_data[b] into OC bank b.
    //
    // Allows either:
    //   - Full 8-byte group write
    //   - Partial bank writes
    // ========================================================
    input logic       wr_en,
    input logic       wr_pp,
    input logic [7:0] wr_addr,

    input logic [7:0] wr_bank_we,
    input logic [7:0] wr_data [0:7],

    // ========================================================
    // Compute Read Port
    //
    // All eight OC banks read the same physical row.
    // ========================================================
    input  logic       rd_en,
    input  logic       rd_pp,
    input  logic [7:0] rd_addr,

    output logic [7:0] rd_data [0:7],
    output logic       rd_valid
);

    localparam int NUM_SETS   = 2;
    localparam int NUM_BANKS  = 8;
    localparam int BANK_DEPTH = 256;


    // ========================================================
    // 1-3. WBUF data: 2 sets x 8 OC banks x 256x8 1RW SRAM.
    // ORIGINAL: weight_mem[pp][bank][addr], independent bank WE.
    // ABSTRACT: same memory organization, one 1RW macro per bank.
    // Read returns data at the same rising edge as rd_valid.
    // ========================================================
    logic rd_pp_hold;
    wire [7:0] data_q [0:1][0:7];
    for (genvar pp=0; pp<2; pp=pp+1) begin : g_wbuf_pp
        for (genvar bank=0; bank<8; bank=bank+1) begin : g_wbuf_bank
            wire wsel = wr_en && wr_bank_we[bank] && (wr_pp == pp);
            wire rsel = rd_en && (rd_pp == pp);
            wire cs   = wsel || rsel;
            wire [7:0] addr = wsel ? wr_addr : rd_addr;
            npu_mem_1rw_abstract #(.AW(8), .DW(8)) u_data_sram (
                .clk(clk), .cs(cs), .we(wsel), .addr(addr),
                .din(wr_data[bank]), .dout(data_q[pp][bank])
            );
`ifndef SYNTHESIS
            always @(posedge clk) begin
                if (wsel && rsel)
                    $error("WBUF same set/bank concurrent R/W unsupported by 1RW macro abstraction");
            end
`endif
        end
    end
    always_ff @(posedge clk) begin
        if (rd_en) rd_pp_hold <= rd_pp;
    end
    always_comb begin
        for (int b=0; b<8; b=b+1)
            rd_data[b] = data_q[rd_pp_hold][b];
    end

    // ========================================================
    // 4. Read Valid
    //
    // rd_valid aligns with the registered read data.
    // ========================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            rd_valid <= 1'b0;
        else
            rd_valid <= rd_en;
    end

endmodule
// ============================================================
// NPU Input Buffer
//
// Structure:
//   Ping / Pong
//     × 8 physical banks
//     × 64 rows
//     × 32 bits
//
// Capacity:
//   2 sets × 8 banks × 64 × 32 bits = 4 KiB
//
// One logical input entry:
//   8 INT8 channels = 64 bits
//
// Physical representation:
//   {logical_row[4:0], 1'b0} -> IC0..IC3
//   {logical_row[4:0], 1'b1} -> IC4..IC7
//
// V7 Group-Boundary Meta:
//   Ping / Pong × 8 banks × 8 group boundaries × 5 bits
//
// Address generation and bank mapping are external.
// ============================================================

module input_buffer (
    input logic clk,
    input logic rst_n,

    // ========================================================
    // Load Write Port
    // One physical bank, one 32-bit word per cycle.
    // ========================================================
    input logic        wr_en,
    input logic        wr_pp,
    input logic [2:0]  wr_bank,
    input logic [5:0]  wr_addr,
    input logic [31:0] wr_data,

    // ========================================================
    // Compute Read Port
    // Eight physical banks read in parallel.
    // Each bank has its own 6-bit address.
    // ========================================================
    input  logic        rd_en,
    input  logic        rd_pp,
    input  logic [5:0]  rd_addr [0:7],

    output logic [31:0] rd_data [0:7],
    output logic        rd_valid,

    // ========================================================
    // V7 Group Boundary Meta Write: save G1..G8 at group
    // boundaries. G0 is structurally zero.
    // ========================================================
    input logic       meta_we,
    input logic       meta_wpp,
    input logic [2:0] meta_wslot,
    input logic [4:0] meta_wbase [0:7],

    // V7 combinational query from C0_0; eight independent banks.
    // meta_phase_base is the starting Entry count in the current
    // 8-group period, including the second-row midpoint if requested.
    input  logic       meta_rpp,
    input  logic [2:0] meta_rgroup [0:7],
    input  logic       meta_rsecond [0:7],
    output logic [4:0] meta_phase_base [0:7],
    output logic [4:0] meta_period_base [0:7]

);

    localparam int NUM_SETS    = 2;
    localparam int NUM_BANKS   = 8;
    localparam int DATA_DEPTH  = 64;
    localparam int META_GROUPS = 8;

    // ========================================================
    // 1-3. IBUF data: 2 sets x 8 physical 1RW memory boundaries.
    // ORIGINAL: data_mem[pp][bank][addr] synchronous write/read.
    // ABSTRACT: individual 64x32 1RW banks; this wrapper retains
    //           ownership decode, read-valid, and ROW-BASE META.
    // Every physical bank supports one READ OR one WRITE per cycle.
    // Ping/Pong ownership is expected to prevent same-bank conflict.
    // Synchronous data is stored in primitive output q. Select pp
    // is captured on the read edge, preserving the one-edge latency.
    // ========================================================
    logic rd_pp_hold;
    wire [31:0] data_q [0:1][0:7];
    for (genvar pp=0; pp<2; pp=pp+1) begin : g_ibuf_pp
        for (genvar bank=0; bank<8; bank=bank+1) begin : g_ibuf_bank
            wire wsel = wr_en && (wr_pp == pp) && (wr_bank == bank);
            wire rsel = rd_en && (rd_pp == pp);
            wire cs   = wsel || rsel;
            wire [5:0] addr = wsel ? wr_addr : rd_addr[bank];
            npu_mem_1rw_abstract #(.AW(6), .DW(32)) u_data_sram (
                .clk(clk), .cs(cs), .we(wsel), .addr(addr),
                .din(wr_data), .dout(data_q[pp][bank])
            );
`ifndef SYNTHESIS
            always @(posedge clk) begin
                if (wsel && rsel)
                    $error("IBUF same set/bank concurrent R/W unsupported by 1RW macro abstraction");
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
    // rd_valid describes the data captured at the same edge.
    // No extra data pipeline stage is inserted.
    // ========================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            rd_valid <= 1'b0;
        else
            rd_valid <= rd_en;
    end


    // ========================================================
    // V7: each slot k holds G_(k+1), the Bank Entry count at
    // the boundary immediately before group k+1. G0=0.
    // G8 is both the last boundary and the 8-group period delta.
    // 2 PP * 8 banks * 8 slots * 5 bits = 640 bits.
    // ========================================================
    logic [4:0] group_boundary
        [0:NUM_SETS-1][0:NUM_BANKS-1][0:META_GROUPS-1];

    always_ff @(posedge clk) begin
        if (meta_we) begin
            for (int b=0; b<NUM_BANKS; b++) begin
                group_boundary[meta_wpp][b][meta_wslot] <= meta_wbase[b];
            end
        end
    end

    // Both boundary selects are combinational. For stride_h=2 the
    // group contains two rows with identical Entry counts; the
    // second row starts at midpoint (G_u + G_(u+1))/2.
    // Reads of uninitialized slots never occur for legal completed
    // tiles: a valid second row guarantees the next boundary exists.
    always_comb begin
        for (int b=0; b<NUM_BANKS; b++) begin
            logic [4:0] current_boundary;
            logic [4:0] following_boundary;
            logic [5:0] midpoint_sum;
            current_boundary = 5'd0;
            if (meta_rgroup[b] != 3'd0)
                current_boundary = group_boundary[meta_rpp][b][meta_rgroup[b]-3'd1];
            following_boundary = group_boundary[meta_rpp][b][meta_rgroup[b]];
            midpoint_sum = {1'b0,current_boundary} + {1'b0,following_boundary};
            meta_phase_base[b] = meta_rsecond[b]
                               ? midpoint_sum[5:1] : current_boundary;
            meta_period_base[b] = group_boundary[meta_rpp][b][3'd7];
        end
    end
endmodule

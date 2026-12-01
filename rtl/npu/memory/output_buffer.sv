`include "../npu_defs.svh"

// ============================================================================
// Module: output_buffer
//
// Purpose
//   P_TILE-local output storage between Postprocess and Output Store.
//
// Physical organization (Freeze):
//   - Two independent banks: bank 0 (Ping) and bank 1 (Pong).
//   - Each bank contains 32 entries.
//   - Each entry is 64 bits = eight signed INT8 output-channel bytes.
//   - One entry represents one spatial position P.
//
// Ports
//   Producer / Postprocess:
//     pp_we, pp_wbank, pp_waddr, pp_wdata
//     Writes one complete 64-bit P entry.
//
//   Consumer / Memory Engine:
//     mem_re, mem_rbank, mem_raddr
//     mem_rvalid, mem_rdata
//     Synchronous read with one-cycle response latency.
//
// Ownership expectation
//   Controller/OBUF ownership rules should ensure Postprocess writes a bank
//   while Output Store reads a different READY bank. The module has physically
//   independent Ping/Pong arrays, so different banks can be accessed in the
//   same cycle.
//
// Address compatibility
//   Address ports remain 16 bits to stay compatible with the existing Memory
//   Engine interface. Only addresses 0..31 are legal. Upper address bits are
//   checked in simulation and invalid accesses are suppressed in hardware.
// ============================================================================

module output_buffer (
    input  logic        clk,
    input  logic        rst_n,

    // Postprocess producer port.
    input  logic        pp_we,
    input  logic        pp_wbank,
    input  logic [15:0] pp_waddr,   // legal entry index: 0..31
    input  logic [63:0] pp_wdata,   // {OC7, OC6, ..., OC0}

    // Memory Engine consumer port: synchronous one-cycle read.
    input  logic        mem_re,
    input  logic        mem_rbank,
    input  logic [15:0] mem_raddr,  // legal entry index: 0..31
    output logic        mem_rvalid,
    output logic [63:0] mem_rdata
);

    localparam integer ENTRIES_PER_BANK = 32;
    localparam integer ADDR_WIDTH       = 5;

    // The 2x32x64 data arrays are abstract 1RW SRAM boundaries.
    // Controller must keep postprocess write and store read in
    // different banks. Original address checks remain below.
    wire [63:0] bank_q [0:1];
    logic mem_rbank_hold;
    logic mem_rdata_nonzero;
    wire  [63:0] abstract_mem_rdata = bank_q[mem_rbank_hold];

    logic pp_addr_valid;
    logic mem_addr_valid;

    always_comb begin
        pp_addr_valid  = (pp_waddr[15:ADDR_WIDTH] == '0);
        mem_addr_valid = (mem_raddr[15:ADDR_WIDTH] == '0);
    end

    // Original data path: synchronous 64-bit read with output hold,
    // asynchronous reset to zero, invalid address -> zero.
    // Macro q is synchronous/holding; wrapper selects the q bank
    // captured at read time. mem_rdata_nonzero reproduces reset and
    // invalid-address zero without an extra registered data stage.
    for (genvar bank=0; bank<2; bank=bank+1) begin : g_obuf_bank
        wire wsel = pp_we && pp_addr_valid && (pp_wbank == bank);
        wire rsel = mem_re && mem_addr_valid && (mem_rbank == bank);
        wire cs = wsel || rsel;
        wire [4:0] addr = wsel ? pp_waddr[4:0] : mem_raddr[4:0];
        npu_mem_1rw_abstract #(.AW(5), .DW(64)) u_data_sram (
            .clk(clk), .cs(cs), .we(wsel), .addr(addr),
            .din(pp_wdata), .dout(bank_q[bank])
        );
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mem_rvalid <= 1'b0;
            mem_rbank_hold <= 1'b0;
            mem_rdata_nonzero <= 1'b0;
        end else begin
            mem_rvalid <= mem_re;
            if (mem_re) begin
                mem_rbank_hold <= mem_rbank;
                mem_rdata_nonzero <= mem_addr_valid;
            end
        end
    end
    always_comb begin
        mem_rdata = mem_rdata_nonzero ? abstract_mem_rdata : 64'd0;
    end

`ifndef SYNTHESIS
    // Invalid addresses are programming/integration errors. Report them
    // without changing the normal hardware interface.
    always_ff @(posedge clk) begin
        if (rst_n && pp_we && !pp_addr_valid) begin
            $error("output_buffer: pp_waddr must be in the range 0..31");
        end

        if (rst_n && mem_re && !mem_addr_valid) begin
            $error("output_buffer: mem_raddr must be in the range 0..31");
        end

        if (rst_n && pp_we && pp_addr_valid && mem_re && mem_addr_valid
            && (pp_wbank == mem_rbank)) begin
            $error("OBUF same-bank concurrent R/W unsupported by 1RW macro abstraction");
        end

        // Same-bank, same-address read/write behavior is deliberately not used
        // by the ownership protocol. Different-bank concurrent access is safe.
        if (rst_n
            && pp_we && pp_addr_valid
            && mem_re && mem_addr_valid
            && (pp_wbank == mem_rbank)
            && (pp_waddr[ADDR_WIDTH-1:0] == mem_raddr[ADDR_WIDTH-1:0])) begin
            $error(
                "output_buffer: same-bank same-address read/write violates OBUF ownership"
            );
        end
    end
`endif

endmodule

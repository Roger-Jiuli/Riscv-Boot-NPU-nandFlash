// NPU synthesis-only abstract 1RW memory boundary.
// No physical SRAM macro is supplied in this project.
// IMPORTANT: the SYNTHESIS view has NO implementation, area, or timing arcs.
// It is NOT an SRAM timing model and must NOT be used for signoff.
// The non-SYNTHESIS view is a behavioral synchronous-read reference model.
// A same-bank simultaneous read/write is not supported by this 1RW abstraction.
module npu_mem_1rw_abstract #(
    parameter integer AW = 6,
    parameter integer DW = 32
) (
    input  wire          clk,
    input  wire          cs,
    input  wire          we,
    input  wire [AW-1:0] addr,
    input  wire [DW-1:0] din,
    output wire [DW-1:0] dout
);
`ifdef SYNTHESIS
    // Deliberately empty. Must be retained as a black box by DC.
    // Its dout has no functional/timing model in this synthesis view.
`else
    reg [DW-1:0] mem [0:(1<<AW)-1];
    reg [DW-1:0] q;
    always @(posedge clk) begin
        if (cs) begin
            if (we) mem[addr] <= din;
            else    q <= mem[addr];
        end
    end
    assign dout = q;
`endif
endmodule

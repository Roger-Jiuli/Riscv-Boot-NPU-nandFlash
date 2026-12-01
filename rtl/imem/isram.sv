module isram #(
    parameter DEPTH = 16384
)(
    input  logic        clk,

    // ============================================================
    // Port A : CPU Instruction Read
    // ============================================================
    input  logic        r_en,
    input  logic [31:0] r_addr,
    output logic [31:0] r_data,

    // ============================================================
    // Port B : Boot Write
    // ============================================================
    input  logic        w_en,
    input  logic [31:0] w_addr,
    input  logic [31:0] w_data,
    input  logic [3:0]  w_strb
);

    logic [31:0] mem [0:DEPTH-1];

    logic [13:0] r_index;
    logic [13:0] w_index;

    // ISRAM base = 0x0001_0000
    assign r_index = r_addr[15:2];
    assign w_index = w_addr[15:2];


    // ============================================================
    // Port A : Synchronous Read
    // ============================================================

    always_ff @(posedge clk) begin
        if (r_en)
            r_data <= mem[r_index];
    end


    // ============================================================
    // Port B : Byte Write
    // ============================================================

    always_ff @(posedge clk) begin
        if (w_en) begin

            if (w_strb[0])
                mem[w_index][7:0] <= w_data[7:0];

            if (w_strb[1])
                mem[w_index][15:8] <= w_data[15:8];

            if (w_strb[2])
                mem[w_index][23:16] <= w_data[23:16];

            if (w_strb[3])
                mem[w_index][31:24] <= w_data[31:24];

        end
    end

endmodule
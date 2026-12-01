module i_interconnect (
    input  logic        clk,
    input  logic        rst_n,

    // ============================================================
    // CPU I-side
    // ============================================================
    input  logic        imem_en,
    input  logic [31:0] imem_addr,
    output logic [31:0] imem_rdata,

    // ============================================================
    // Boot ROM
    // ============================================================
    output logic        bootrom_en,
    output logic [31:0] bootrom_addr,
    input  logic [31:0] bootrom_rdata,

    // ============================================================
    // ISRAM Read Port
    // ============================================================
    output logic        isram_en,
    output logic [31:0] isram_addr,
    input  logic [31:0] isram_rdata
);

    // ============================================================
    // Address Select
    // ============================================================

    logic bootrom_sel;
    logic isram_sel;

    typedef enum logic [1:0] {
        SEL_NONE    = 2'b00,
        SEL_BOOTROM = 2'b01,
        SEL_ISRAM   = 2'b10
    } imem_sel_t;

    // Records which memory generated the current response
    imem_sel_t resp_sel;


    // ============================================================
    // Address Decode
    //
    // Boot ROM : 0x0000_0000 ~ 0x0000_0FFF
    // ISRAM    : 0x0001_0000 ~ 0x0001_FFFF
    // ============================================================

    always_comb begin
        bootrom_sel = (imem_addr >= 32'h0000_0000) &&
                      (imem_addr <= 32'h0000_0FFF);

        isram_sel   = (imem_addr >= 32'h0001_0000) &&
                      (imem_addr <= 32'h0001_FFFF);
    end


    // ============================================================
    // Request Routing
    //
    // Address can be sent to both memories.
    // Only the selected memory receives en.
    // ============================================================

    assign bootrom_addr = imem_addr;
    assign isram_addr   = imem_addr;

    assign bootrom_en = imem_en && bootrom_sel;
    assign isram_en   = imem_en && isram_sel;


    // ============================================================
    // Response Select Register
    //
    // Boot ROM / ISRAM are synchronous-read memories.
    //
    // Cycle N:
    //   CPU sends address + request
    //
    // Cycle N+1:
    //   selected memory returns rdata
    //
    // Therefore the memory selection must also be registered.
    //
    // When imem_en == 0, keep resp_sel unchanged because
    // synchronous memory rdata also keeps its previous value.
    // ============================================================

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            resp_sel <= SEL_NONE;
        end
        else if (imem_en) begin
            if (bootrom_sel)
                resp_sel <= SEL_BOOTROM;
            else if (isram_sel)
                resp_sel <= SEL_ISRAM;
            else
                resp_sel <= SEL_NONE;
        end
    end


    // ============================================================
    // Response MUX
    // ============================================================

    always_comb begin
        case (resp_sel)

            SEL_BOOTROM:
                imem_rdata = bootrom_rdata;

            SEL_ISRAM:
                imem_rdata = isram_rdata;

            default:
                // ADDI x0, x0, 0
                // RISC-V NOP
                imem_rdata = 32'h0000_0013;

        endcase
    end

endmodule
module boot_rom #(
    parameter DEPTH = 1024    // 4KB / 4B = 1024 words
)(
    input  logic        clk,
    input  logic        en,
    input  logic [31:0] addr,
    output logic [31:0] rdata
);

    logic [31:0] mem [0:DEPTH-1];

    // 后续由 Bootloader hex 文件初始化
    initial begin
        $readmemh("interconnect/boot_rom.hex", mem);
    end

    // 1-cycle synchronous read
    always_ff @(posedge clk) begin
        if (en)
            rdata <= mem[addr[11:2]];
    end

endmodule
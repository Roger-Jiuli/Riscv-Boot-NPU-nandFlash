`timescale 1ns/1ps

module tb_mmio_monitor (
    input logic        clk,
    input logic        rst_n,
    input logic        mmio_read,
    input logic        mmio_write,
    input logic [11:0] mmio_addr,
    input logic [31:0] mmio_wdata,
    input logic [3:0]  mmio_wstrb,
    input logic [31:0] mmio_rdata,
    input logic        mmio_ready
);
    always @(posedge clk) begin
        if (rst_n === 1'b1) begin
            if ((mmio_read === 1'b1) && (mmio_write === 1'b1))
                $error("[MMIO_MON][MUTEX] read and write asserted together");

            if ((mmio_read || mmio_write) && (mmio_ready !== 1'b1))
                $error("[MMIO_MON][READY] zero-wait register file did not assert READY");

            if (!(mmio_read || mmio_write) && (mmio_ready !== 1'b0))
                $error("[MMIO_MON][IDLE] READY must be low without a request");

            if ((mmio_write === 1'b1) && (mmio_wstrb === 4'b0000))
                $display("[MMIO_MON][INFO] zero-strobe write addr=%03h has no register effect", mmio_addr);

            if (mmio_read && $isunknown(mmio_rdata))
                $error("[MMIO_MON][X] unknown read data at addr=%03h", mmio_addr);
        end
    end
endmodule

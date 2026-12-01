`timescale 1ns/1ps

module tb_mmio_driver (
    input  logic        clk,
    output logic        mmio_read,
    output logic        mmio_write,
    output logic [11:0] mmio_addr,
    output logic [31:0] mmio_wdata,
    output logic [3:0]  mmio_wstrb,
    input  logic [31:0] mmio_rdata,
    input  logic        mmio_ready
);
    initial begin
        mmio_read  = 1'b0;
        mmio_write = 1'b0;
        mmio_addr  = '0;
        mmio_wdata = '0;
        mmio_wstrb = '0;
    end

    task automatic write32(
        input logic [11:0] addr,
        input logic [31:0] data,
        input logic [3:0]  strb,
        input int unsigned timeout_cycles
    );
        bit accepted;
        accepted = 1'b0;
        @(negedge clk);
        mmio_addr  = addr;
        mmio_wdata = data;
        mmio_wstrb = strb;
        mmio_write = 1'b1;
        mmio_read  = 1'b0;

        for (int unsigned n = 0; n < timeout_cycles; n++) begin
            @(posedge clk);
            if (mmio_ready === 1'b1) begin
                accepted = 1'b1;
                break;
            end
        end

        @(negedge clk);
        mmio_write = 1'b0;
        mmio_addr  = '0;
        mmio_wdata = '0;
        mmio_wstrb = '0;

        if (!accepted)
            $fatal(1, "[TB][MMIO][TIMEOUT] write32 addr=0x%03h", addr);
    endtask

    task automatic read32(
        input  logic [11:0] addr,
        output logic [31:0] data,
        input  int unsigned timeout_cycles
    );
        bit accepted;
        accepted = 1'b0;
        data = 'x;
        @(negedge clk);
        mmio_addr  = addr;
        mmio_wstrb = 4'h0;
        mmio_read  = 1'b1;
        mmio_write = 1'b0;

        for (int unsigned n = 0; n < timeout_cycles; n++) begin
            @(posedge clk);
            if (mmio_ready === 1'b1) begin
                data = mmio_rdata;
                accepted = 1'b1;
                break;
            end
        end

        @(negedge clk);
        mmio_read = 1'b0;
        mmio_addr = '0;

        if (!accepted)
            $fatal(1, "[TB][MMIO][TIMEOUT] read32 addr=0x%03h", addr);
    endtask
endmodule

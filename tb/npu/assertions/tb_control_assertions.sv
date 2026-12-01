`timescale 1ns/1ps

module tb_control_assertions (
    input logic clk,
    input logic rst_n,
    input logic npu_busy,
    input logic npu_done,
    input logic npu_start_ready,
    input logic start_pulse,
    input logic output_store_start,
    input logic [1:0] obuf_busy
);
    logic start_ready_q;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            start_ready_q <= 1'b0;
        end else begin
            start_ready_q <= npu_start_ready;

            if (npu_start_ready && npu_busy)
                $error("[ASSERT][START_READY_BUSY] start_ready and busy both high");

            if (start_pulse && !npu_start_ready)
                $error("[ASSERT][START_WHILE_BUSY] regfile emitted start pulse while controller not ready");

            if (output_store_start && (obuf_busy == 2'b00))
                $error("[ASSERT][STORE_WITHOUT_READY_BANK] output_store_start without an owned OBUF bank");

            if ((obuf_busy != 2'b00) && !npu_busy)
                $error("[ASSERT][BUSY_OWNERSHIP] NPU busy low while OBUF bank remains owned");
        end
    end
endmodule

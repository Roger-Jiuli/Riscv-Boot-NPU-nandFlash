`timescale 1ns/1ps

module tb_reset_driver (
    input  logic clk,
    output logic rst_n
);
    initial rst_n = 1'b0;

    task automatic assert_reset(input int unsigned cycles);
        @(negedge clk);
        rst_n = 1'b0;
        repeat (cycles) @(posedge clk);
    endtask

    task automatic release_reset;
        @(negedge clk);
        rst_n = 1'b1;
    endtask

    task automatic reset_dut(
        input int unsigned reset_cycles,
        input int unsigned post_reset_cycles
    );
        @(negedge clk);
        rst_n = 1'b0;

        repeat (reset_cycles)
            @(posedge clk);

        @(negedge clk);
        rst_n = 1'b1;

        repeat (post_reset_cycles)
            @(posedge clk);
    endtask
endmodule

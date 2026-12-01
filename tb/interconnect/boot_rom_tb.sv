`timescale 1ns/1ps

module boot_rom_tb;

    logic        clk;
    logic        en;
    logic [31:0] addr;
    logic [31:0] rdata;

    integer error_count;

    boot_rom u_boot_rom (
        .clk   (clk),
        .en    (en),
        .addr  (addr),
        .rdata (rdata)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;


    task automatic check_data(
        input logic [31:0] expected,
        input string       name
    );
        begin
            #1;
            if (rdata !== expected) begin
                $display("[FAIL] %s expected=%08h actual=%08h",
                         name, expected, rdata);
                error_count++;
            end
            else begin
                $display("[PASS] %s data=%08h",
                         name, rdata);
            end
        end
    endtask


    initial begin

        error_count = 0;
        en   = 0;
        addr = 0;


        // ========================================================
        // TEST 1 : Basic synchronous read
        // ========================================================

        @(negedge clk);
        en   = 1;
        addr = 32'h0000_0000;

        @(posedge clk);
        check_data(32'h11111111, "ROM addr 0x00000000");


        // ========================================================
        // TEST 2 : Consecutive read
        // ========================================================

        @(negedge clk);
        addr = 32'h0000_0004;

        @(posedge clk);
        check_data(32'h22222222, "ROM addr 0x00000004");


        @(negedge clk);
        addr = 32'h0000_0008;

        @(posedge clk);
        check_data(32'h33333333, "ROM addr 0x00000008");


        @(negedge clk);
        addr = 32'h0000_000C;

        @(posedge clk);
        check_data(32'h44444444, "ROM addr 0x0000000C");


        // ========================================================
        // TEST 3 : en = 0, rdata must hold
        // ========================================================

        @(negedge clk);
        en   = 0;
        addr = 32'h0000_0000;

        @(posedge clk);
        check_data(32'h44444444, "ROM hold when en=0");


        // ========================================================
        // Result
        // ========================================================

        if (error_count == 0)
            $display("\n[PASS] boot_rom_tb ALL PASS");
        else
            $display("\n[FAIL] boot_rom_tb errors=%0d",
                     error_count);

        #20;
        $finish;

    end

endmodule
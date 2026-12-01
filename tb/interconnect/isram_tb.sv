`timescale 1ns/1ps

module isram_tb;

    logic        clk;

    logic        r_en;
    logic [31:0] r_addr;
    logic [31:0] r_data;

    logic        w_en;
    logic [31:0] w_addr;
    logic [31:0] w_data;
    logic [3:0]  w_strb;

    integer error_count;


    isram u_isram (
        .clk    (clk),

        .r_en   (r_en),
        .r_addr (r_addr),
        .r_data (r_data),

        .w_en   (w_en),
        .w_addr (w_addr),
        .w_data (w_data),
        .w_strb (w_strb)
    );


    initial clk = 0;
    always #5 clk = ~clk;


    task automatic write_word(
        input logic [31:0] addr,
        input logic [31:0] data,
        input logic [3:0]  strb
    );
        begin
            @(negedge clk);

            w_en   = 1;
            w_addr = addr;
            w_data = data;
            w_strb = strb;

            @(posedge clk);

            @(negedge clk);
            w_en = 0;
        end
    endtask


    task automatic read_check(
        input logic [31:0] addr,
        input logic [31:0] expected,
        input string       name
    );
        begin
            @(negedge clk);

            r_en   = 1;
            r_addr = addr;

            @(posedge clk);
            #1;

            if (r_data !== expected) begin
                $display("[FAIL] %s expected=%08h actual=%08h",
                         name, expected, r_data);
                error_count++;
            end
            else begin
                $display("[PASS] %s data=%08h",
                         name, r_data);
            end
        end
    endtask


    initial begin

        error_count = 0;

        r_en   = 0;
        r_addr = 0;

        w_en   = 0;
        w_addr = 0;
        w_data = 0;
        w_strb = 0;


        // ========================================================
        // TEST 1 : Full word write/read
        // ========================================================

        write_word(
            32'h0001_0000,
            32'h11223344,
            4'b1111
        );

        read_check(
            32'h0001_0000,
            32'h11223344,
            "Full word write/read"
        );


        // ========================================================
        // TEST 2 : Byte lane 0
        //
        // 11223344
        //       AA
        // -> 112233AA
        // ========================================================

        write_word(
            32'h0001_0000,
            32'h000000AA,
            4'b0001
        );

        read_check(
            32'h0001_0000,
            32'h112233AA,
            "WSTRB lane0"
        );


        // ========================================================
        // TEST 3 : Byte lane 1
        //
        // -> 1122BBAA
        // ========================================================

        write_word(
            32'h0001_0000,
            32'h0000BB00,
            4'b0010
        );

        read_check(
            32'h0001_0000,
            32'h1122BBAA,
            "WSTRB lane1"
        );


        // ========================================================
        // TEST 4 : Byte lane 2
        //
        // -> 11CCBBAA
        // ========================================================

        write_word(
            32'h0001_0000,
            32'h00CC0000,
            4'b0100
        );

        read_check(
            32'h0001_0000,
            32'h11CCBBAA,
            "WSTRB lane2"
        );


        // ========================================================
        // TEST 5 : Byte lane 3
        //
        // -> DDCCBBAA
        // ========================================================

        write_word(
            32'h0001_0000,
            32'hDD000000,
            4'b1000
        );

        read_check(
            32'h0001_0000,
            32'hDDCCBBAA,
            "WSTRB lane3"
        );


        // ========================================================
        // TEST 6 : Different address
        // ========================================================

        write_word(
            32'h0001_0004,
            32'hCAFEBABE,
            4'b1111
        );

        read_check(
            32'h0001_0004,
            32'hCAFEBABE,
            "Different address"
        );


        // Original address must not be changed
        read_check(
            32'h0001_0000,
            32'hDDCCBBAA,
            "Address isolation"
        );


        // ========================================================
        // TEST 7 : r_en = 0, output hold
        // ========================================================

        @(negedge clk);

        r_en   = 0;
        r_addr = 32'h0001_0004;

        @(posedge clk);
        #1;

        if (r_data !== 32'hDDCCBBAA) begin
            $display("[FAIL] Read data hold");
            error_count++;
        end
        else begin
            $display("[PASS] Read data hold");
        end


        // ========================================================
        // Result
        // ========================================================

        if (error_count == 0)
            $display("\n[PASS] isram_tb ALL PASS");
        else
            $display("\n[FAIL] isram_tb errors=%0d",
                     error_count);

        #20;
        $finish;

    end

endmodule
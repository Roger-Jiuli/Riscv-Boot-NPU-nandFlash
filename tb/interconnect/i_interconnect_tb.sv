`timescale 1ns/1ps

module i_interconnect_tb;

    logic clk;
    logic rst_n;

    logic        imem_en;
    logic [31:0] imem_addr;
    logic [31:0] imem_rdata;

    logic        bootrom_en;
    logic [31:0] bootrom_addr;
    logic [31:0] bootrom_rdata;

    logic        isram_en;
    logic [31:0] isram_addr;
    logic [31:0] isram_rdata;

    integer error_count;


    i_interconnect u_i_interconnect (
        .clk            (clk),
        .rst_n          (rst_n),

        .imem_en        (imem_en),
        .imem_addr      (imem_addr),
        .imem_rdata     (imem_rdata),

        .bootrom_en     (bootrom_en),
        .bootrom_addr   (bootrom_addr),
        .bootrom_rdata  (bootrom_rdata),

        .isram_en       (isram_en),
        .isram_addr     (isram_addr),
        .isram_rdata    (isram_rdata)
    );


    initial clk = 0;
    always #5 clk = ~clk;


    task automatic check(
        input logic condition,
        input string name
    );
        begin
            if (!condition) begin
                $display("[FAIL] %s", name);
                error_count++;
            end
            else begin
                $display("[PASS] %s", name);
            end
        end
    endtask


    initial begin

        error_count = 0;

        rst_n = 0;

        imem_en   = 0;
        imem_addr = 0;

        // Fake memory responses
        bootrom_rdata = 32'hAAAA_AAAA;
        isram_rdata   = 32'hBBBB_BBBB;


        repeat (2)
            @(posedge clk);

        rst_n = 1;


        // ========================================================
        // TEST 1 : Boot ROM request routing
        // ========================================================

        @(negedge clk);

        imem_en   = 1;
        imem_addr = 32'h0000_0100;

        #1;

        check(
            bootrom_en && !isram_en,
            "BootROM request select"
        );

        check(
            bootrom_addr == 32'h0000_0100,
            "BootROM address routing"
        );


        // request sampled
        @(posedge clk);
        #1;

        check(
            imem_rdata == 32'hAAAA_AAAA,
            "BootROM response routing"
        );


        // ========================================================
        // TEST 2 : ISRAM request routing
        // ========================================================

        @(negedge clk);

        imem_addr = 32'h0001_0100;

        #1;

        check(
            !bootrom_en && isram_en,
            "ISRAM request select"
        );

        check(
            isram_addr == 32'h0001_0100,
            "ISRAM address routing"
        );


        @(posedge clk);
        #1;

        check(
            imem_rdata == 32'hBBBB_BBBB,
            "ISRAM response routing"
        );


        // ========================================================
        // TEST 3 : imem_en = 0
        // ========================================================

        @(negedge clk);

        imem_en   = 0;
        imem_addr = 32'h0000_0000;

        #1;

        check(
            !bootrom_en && !isram_en,
            "No request when imem_en=0"
        );


        // ========================================================
        // TEST 4 : Invalid address
        // ========================================================

        @(negedge clk);

        imem_en   = 1;
        imem_addr = 32'h2000_0000;

        #1;

        check(
            !bootrom_en && !isram_en,
            "Invalid address no memory selected"
        );


        @(posedge clk);
        #1;

        check(
            imem_rdata == 32'h0000_0013,
            "Invalid address returns NOP"
        );


        // ========================================================
        // TEST 5 : Back-to-back ROM -> ISRAM
        // ========================================================

        @(negedge clk);

        bootrom_rdata = 32'h1111_1111;
        isram_rdata   = 32'h2222_2222;

        imem_en   = 1;
        imem_addr = 32'h0000_0000;


        // ROM request sampled
        @(posedge clk);
        #1;

        check(
            imem_rdata == 32'h1111_1111,
            "ROM response before ROM->ISRAM switch"
        );


        // Immediately issue ISRAM request
        @(negedge clk);

        imem_addr = 32'h0001_0000;

        #1;

        check(
            !bootrom_en && isram_en,
            "ROM->ISRAM request switch"
        );


        @(posedge clk);
        #1;

        check(
            imem_rdata == 32'h2222_2222,
            "ISRAM response after ROM->ISRAM switch"
        );


        // ========================================================
        // TEST 6 : Back-to-back ISRAM -> ROM
        // ========================================================

        @(negedge clk);

        imem_addr = 32'h0000_0004;

        #1;

        check(
            bootrom_en && !isram_en,
            "ISRAM->ROM request switch"
        );


        @(posedge clk);
        #1;

        check(
            imem_rdata == 32'h1111_1111,
            "ROM response after ISRAM->ROM switch"
        );


        // ========================================================
        // Result
        // ========================================================

        if (error_count == 0)
            $display("\n[PASS] i_interconnect_tb ALL PASS");
        else
            $display("\n[FAIL] i_interconnect_tb errors=%0d",
                     error_count);

        #20;
        $finish;

    end

endmodule
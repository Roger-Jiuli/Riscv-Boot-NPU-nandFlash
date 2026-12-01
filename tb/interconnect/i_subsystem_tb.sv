`timescale 1ns/1ps

module i_subsystem_tb;

    logic clk;
    logic rst_n;

    // CPU I-side
    logic        imem_en;
    logic [31:0] imem_addr;
    logic [31:0] imem_rdata;

    // Boot ROM
    logic        bootrom_en;
    logic [31:0] bootrom_addr;
    logic [31:0] bootrom_rdata;

    // ISRAM
    logic        isram_en;
    logic [31:0] isram_addr;
    logic [31:0] isram_rdata;

    // ISRAM write port
    logic        isram_w_en;
    logic [31:0] isram_w_addr;
    logic [31:0] isram_w_data;
    logic [3:0]  isram_w_strb;

    integer error_count;


    // ============================================================
    // Interconnect
    // ============================================================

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


    // ============================================================
    // Boot ROM
    // ============================================================

    boot_rom u_boot_rom (
        .clk   (clk),
        .en    (bootrom_en),
        .addr  (bootrom_addr),
        .rdata (bootrom_rdata)
    );


    // ============================================================
    // ISRAM
    // ============================================================

    isram u_isram (
        .clk    (clk),

        .r_en   (isram_en),
        .r_addr (isram_addr),
        .r_data (isram_rdata),

        .w_en   (isram_w_en),
        .w_addr (isram_w_addr),
        .w_data (isram_w_data),
        .w_strb (isram_w_strb)
    );


    initial clk = 0;
    always #5 clk = ~clk;


    task automatic check_data(
        input logic [31:0] expected,
        input string name
    );
        begin
            #1;

            if (imem_rdata !== expected) begin
                $display(
                    "[FAIL] %s expected=%08h actual=%08h",
                    name,
                    expected,
                    imem_rdata
                );

                error_count++;
            end
            else begin
                $display(
                    "[PASS] %s data=%08h",
                    name,
                    imem_rdata
                );
            end
        end
    endtask


    task automatic write_isram(
        input logic [31:0] addr,
        input logic [31:0] data
    );
        begin

            @(negedge clk);

            isram_w_en   = 1;
            isram_w_addr = addr;
            isram_w_data = data;
            isram_w_strb = 4'b1111;

            @(posedge clk);

            @(negedge clk);
            isram_w_en = 0;

        end
    endtask


    initial begin

        error_count = 0;

        rst_n = 0;

        imem_en   = 0;
        imem_addr = 0;

        isram_w_en   = 0;
        isram_w_addr = 0;
        isram_w_data = 0;
        isram_w_strb = 0;


        repeat (2)
            @(posedge clk);

        rst_n = 1;


        // ========================================================
        // Prepare ISRAM
        // ========================================================

        write_isram(
            32'h0001_0000,
            32'hAAAA_0001
        );

        write_isram(
            32'h0001_0004,
            32'hBBBB_0002
        );


        // ========================================================
        // TEST 1 : Real Boot ROM path
        // ========================================================

        @(negedge clk);

        imem_en   = 1;
        imem_addr = 32'h0000_0000;

        @(posedge clk);

        check_data(
            32'h11111111,
            "Subsystem BootROM read 0"
        );


        @(negedge clk);

        imem_addr = 32'h0000_0004;

        @(posedge clk);

        check_data(
            32'h22222222,
            "Subsystem BootROM read 1"
        );


        // ========================================================
        // TEST 2 : Real ISRAM path
        // ========================================================

        @(negedge clk);

        imem_addr = 32'h0001_0000;

        @(posedge clk);

        check_data(
            32'hAAAA_0001,
            "Subsystem ISRAM read 0"
        );


        @(negedge clk);

        imem_addr = 32'h0001_0004;

        @(posedge clk);

        check_data(
            32'hBBBB_0002,
            "Subsystem ISRAM read 1"
        );


        // ========================================================
        // TEST 3 : Back-to-back region switch
        // ========================================================

        @(negedge clk);

        imem_addr = 32'h0000_0000;

        @(posedge clk);

        check_data(
            32'h11111111,
            "Switch test ROM"
        );


        @(negedge clk);

        imem_addr = 32'h0001_0000;

        @(posedge clk);

        check_data(
            32'hAAAA_0001,
            "Switch test ISRAM"
        );


        // ========================================================
        // Result
        // ========================================================

        if (error_count == 0)
            $display("\n[PASS] i_subsystem_tb ALL PASS");
        else
            $display("\n[FAIL] i_subsystem_tb errors=%0d",
                     error_count);

        #20;
        $finish;

    end

endmodule
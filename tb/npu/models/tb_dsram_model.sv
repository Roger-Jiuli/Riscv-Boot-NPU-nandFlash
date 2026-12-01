`timescale 1ns/1ps

module tb_dsram_model #(
    parameter int MEM_WORDS = 65536
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic        arready_enable,
    input  logic        awready_enable,
    input  logic        wready_enable,
    input  logic        rvalid_enable,
    input  logic        random_r_gaps,
    input  logic        random_w_stalls,

    input  logic        arvalid,
    output logic        arready,
    input  logic [31:0] araddr,
    input  logic [15:0] arlen,

    output logic        rvalid,
    input  logic        rready,
    output logic [31:0] rdata,
    output logic        rlast,

    input  logic        awvalid,
    output logic        awready,
    input  logic [31:0] awaddr,
    input  logic [15:0] awlen,

    input  logic        wvalid,
    output logic        wready,
    input  logic [31:0] wdata,
    input  logic [3:0]  wstrb,
    input  logic        wlast
);
    logic [31:0] mem [0:MEM_WORDS-1];

    logic        rd_active_q;
    logic [31:0] rd_addr_q;
    logic [15:0] rd_remaining_q;
    logic [31:0] rd_word_q;
    logic [3:0]  rd_gap_q;

    logic        wr_active_q;
    logic [31:0] wr_addr_q;
    logic [15:0] wr_remaining_q;

    logic [15:0] lfsr_q;
    logic [3:0]  w_gap_q;

    integer i;
    integer wr_mem_index;
    logic [31:0] wr_merged_word;

    function automatic int unsigned word_index(input logic [31:0] byte_addr);
        word_index = (byte_addr >> 2) % MEM_WORDS;
    endfunction

    function automatic logic [15:0] lfsr_next(input logic [15:0] value);
        lfsr_next = {value[14:0], value[15] ^ value[13] ^ value[12] ^ value[10]};
    endfunction

    assign arready = rst_n && arready_enable && !rd_active_q && !rvalid;
    assign awready = rst_n && awready_enable && !wr_active_q;
    assign wready  = rst_n && wready_enable && wr_active_q
                     && (!random_w_stalls || (lfsr_q[2:0] != 3'b000));

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_active_q    <= 1'b0;
            rd_addr_q      <= '0;
            rd_remaining_q <= '0;
            rd_word_q      <= '0;
            rd_gap_q       <= '0;
            rvalid         <= 1'b0;
            rdata          <= '0;
            rlast          <= 1'b0;

            wr_active_q    <= 1'b0;
            wr_addr_q      <= '0;
            wr_remaining_q <= '0;
            w_gap_q        <= '0;
            lfsr_q         <= 16'h1D0F;
        end else begin
            lfsr_q <= lfsr_next(lfsr_q);

            if (arvalid && arready) begin
                if (arlen == 16'd0)
                    $error("[DSRAM_MODEL] ARLEN=0 violates beat-count contract");
                rd_active_q     <= 1'b1;
                rd_addr_q       <= araddr;
                rd_remaining_q  <= arlen;
                rd_gap_q        <= '0;
            end

            // A presented R beat remains stable until an RVALID/RREADY
            // handshake. With random_r_gaps=0, the next beat is presented
            // immediately after the previous beat is accepted.
            if (rvalid && !rready) begin
                rvalid <= 1'b1;
            end else if (rvalid && rready) begin
                if (rd_remaining_q == 16'd1) begin
                    rvalid         <= 1'b0;
                    rlast          <= 1'b0;
                    rd_active_q    <= 1'b0;
                    rd_remaining_q <= '0;
                end else begin
                    rd_addr_q      <= rd_addr_q + 32'd4;
                    rd_remaining_q <= rd_remaining_q - 16'd1;
                    if (random_r_gaps) begin
                        rvalid   <= 1'b0;
                        rd_gap_q <= {1'b0,lfsr_q[2:0]} + 4'd1;
                    end else if (rvalid_enable) begin
                        rdata  <= mem[word_index(rd_addr_q + 32'd4)];
                        rlast  <= (rd_remaining_q == 16'd2);
                        rvalid <= 1'b1;
                    end else begin
                        rvalid <= 1'b0;
                    end
                end
            end else if (rd_active_q && !rvalid && rvalid_enable) begin
                if (rd_gap_q != 0) begin
                    rd_gap_q <= rd_gap_q - 4'd1;
                end else begin
                    rdata  <= mem[word_index(rd_addr_q)];
                    rlast  <= (rd_remaining_q == 16'd1);
                    rvalid <= 1'b1;
                end
            end

            if (awvalid && awready) begin
                if (awlen == 16'd0)
                    $error("[DSRAM_MODEL] AWLEN=0 violates beat-count contract");
                wr_active_q    <= 1'b1;
                wr_addr_q      <= awaddr;
                wr_remaining_q <= awlen;
            end

            if (wvalid && wready) begin
                // Use a whole-word read/modify/write instead of a variable
                // indexed memory byte part-select NBA. ModelSim 10.5b can
                // ICE on: mem[index][variable_part_select] <= value.
                wr_mem_index = (wr_addr_q >> 2) % MEM_WORDS;
                wr_merged_word = mem[wr_mem_index];
                for (integer byte_idx = 0; byte_idx < 4; byte_idx = byte_idx + 1) begin
                    if (wstrb[byte_idx]) begin
                        case (byte_idx)
                            0: wr_merged_word[7:0]   = wdata[7:0];
                            1: wr_merged_word[15:8]  = wdata[15:8];
                            2: wr_merged_word[23:16] = wdata[23:16];
                            3: wr_merged_word[31:24] = wdata[31:24];
                        endcase
                    end
                end
                mem[wr_mem_index] <= wr_merged_word;

                if (wlast !== (wr_remaining_q == 16'd1))
                    $error("[DSRAM_MODEL][WLAST] WLAST=%b expected=%b addr=%08h remaining=%0d",
                           wlast, (wr_remaining_q == 16'd1), wr_addr_q, wr_remaining_q);

                if (wr_remaining_q == 16'd1) begin
                    wr_active_q    <= 1'b0;
                    wr_remaining_q <= '0;
                end else begin
                    wr_addr_q      <= wr_addr_q + 32'd4;
                    wr_remaining_q <= wr_remaining_q - 16'd1;
                end
            end
        end
    end

    initial begin
        for (i = 0; i < MEM_WORDS; i++)
            mem[i] = 32'd0;
    end
endmodule

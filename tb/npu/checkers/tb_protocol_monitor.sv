`timescale 1ns/1ps

module tb_protocol_monitor (
    input logic clk,
    input logic rst_n,

    input logic        arvalid,
    input logic        arready,
    input logic [31:0] araddr,
    input logic [15:0] arlen,

    input logic        rvalid,
    input logic        rready,
    input logic [31:0] rdata,
    input logic        rlast,

    input logic        awvalid,
    input logic        awready,
    input logic [31:0] awaddr,
    input logic [15:0] awlen,

    input logic        wvalid,
    input logic        wready,
    input logic [31:0] wdata,
    input logic [3:0]  wstrb,
    input logic        wlast
);
    logic        ar_stalled_q;
    logic [31:0] araddr_q;
    logic [15:0] arlen_q;

    logic        r_stalled_q;
    logic [31:0] rdata_q;
    logic        rlast_q;
    logic [15:0] r_remaining_q;
    logic        r_active_q;

    logic        aw_stalled_q;
    logic [31:0] awaddr_q;
    logic [15:0] awlen_q;

    logic        w_stalled_q;
    logic [31:0] wdata_q;
    logic [3:0]  wstrb_q;
    logic        wlast_q;
    logic [15:0] w_remaining_q;
    logic        w_active_q;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ar_stalled_q <= 1'b0;
            araddr_q     <= '0;
            arlen_q      <= '0;
            r_stalled_q  <= 1'b0;
            rdata_q      <= '0;
            rlast_q      <= 1'b0;
            r_remaining_q<= '0;
            r_active_q   <= 1'b0;
            aw_stalled_q <= 1'b0;
            awaddr_q     <= '0;
            awlen_q      <= '0;
            w_stalled_q  <= 1'b0;
            wdata_q      <= '0;
            wstrb_q      <= '0;
            wlast_q      <= 1'b0;
            w_remaining_q<= '0;
            w_active_q   <= 1'b0;
        end else begin
            if (ar_stalled_q && ({arvalid, araddr, arlen} !== {1'b1, araddr_q, arlen_q}))
                $error("[PROTOCOL][AR_STABILITY] payload changed while stalled");
            if (r_stalled_q && ({rvalid, rdata, rlast} !== {1'b1, rdata_q, rlast_q}))
                $error("[PROTOCOL][R_STABILITY] payload changed while stalled");
            if (aw_stalled_q && ({awvalid, awaddr, awlen} !== {1'b1, awaddr_q, awlen_q}))
                $error("[PROTOCOL][AW_STABILITY] payload changed while stalled");
            if (w_stalled_q && ({wvalid, wdata, wstrb, wlast} !== {1'b1, wdata_q, wstrb_q, wlast_q}))
                $error("[PROTOCOL][W_STABILITY] payload changed while stalled");

            ar_stalled_q <= arvalid && !arready;
            if (arvalid && !arready) begin araddr_q <= araddr; arlen_q <= arlen; end

            if (arvalid && arready) begin
                if (arlen == 0) $error("[PROTOCOL][ARLEN] zero beat count");
                if (r_active_q) $error("[PROTOCOL][READ_OVERLAP] new AR before previous R burst completed");
                r_active_q    <= 1'b1;
                r_remaining_q <= arlen;
            end

            r_stalled_q <= rvalid && !rready;
            if (rvalid && !rready) begin rdata_q <= rdata; rlast_q <= rlast; end

            if (rvalid && rready) begin
                if (!r_active_q) $error("[PROTOCOL][UNSOLICITED_R] R beat without accepted AR");
                if (rlast !== (r_remaining_q == 16'd1))
                    $error("[PROTOCOL][RLAST] RLAST=%b expected=%b remaining=%0d",
                           rlast, (r_remaining_q == 16'd1), r_remaining_q);
                if (r_remaining_q == 16'd1) begin
                    r_active_q <= 1'b0;
                    r_remaining_q <= '0;
                end else begin
                    r_remaining_q <= r_remaining_q - 16'd1;
                end
            end

            aw_stalled_q <= awvalid && !awready;
            if (awvalid && !awready) begin awaddr_q <= awaddr; awlen_q <= awlen; end

            if (awvalid && awready) begin
                if (awlen == 0) $error("[PROTOCOL][AWLEN] zero beat count");
                if (w_active_q) $error("[PROTOCOL][WRITE_OVERLAP] new AW before previous W burst completed");
                w_active_q    <= 1'b1;
                w_remaining_q <= awlen;
            end

            w_stalled_q <= wvalid && !wready;
            if (wvalid && !wready) begin
                wdata_q <= wdata;
                wstrb_q <= wstrb;
                wlast_q <= wlast;
            end

            if (wvalid && wready) begin
                if (!w_active_q) $error("[PROTOCOL][UNSOLICITED_W] W beat without accepted AW");
                if (wlast !== (w_remaining_q == 16'd1))
                    $error("[PROTOCOL][WLAST] WLAST=%b expected=%b remaining=%0d",
                           wlast, (w_remaining_q == 16'd1), w_remaining_q);
                if (w_remaining_q == 16'd1) begin
                    w_active_q <= 1'b0;
                    w_remaining_q <= '0;
                end else begin
                    w_remaining_q <= w_remaining_q - 16'd1;
                end
            end
        end
    end
endmodule

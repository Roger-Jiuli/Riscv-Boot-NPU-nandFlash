
    // ============================================================
    // V3-V8 reusable verification procedures
    // All procedures drive/check the existing DUT hierarchy.
    // No DUT RTL is modified.
    // ============================================================

    function automatic logic signed [7:0] tb_input_pattern(
        input integer y, input integer x, input integer c, input integer seed
    );
        integer v;
        begin
            // V6.24-V6.28 only: each output P has a distinct input value.
            // Cin=1, K=1 and unit weights make result(P) = x - 16,
            // avoiding repeated PSUM values that could hide a wrong P mux.
            if (seed == 9040)
                // V4.40: IC- and P-dependent data reveals token/data skew.
                v = ((y*31+x*17+c*5) % 121) - 60;
            else if ((seed >= 60024) && (seed <= 60028))
                v = x - 16;
            else if ((seed >= 9000) && (seed < 9100))
                v = 1;
            else if ((seed >= 1900) && (seed < 2000))
                v = 127;
            else if ((seed >= 1800) && (seed < 1900))
                v = 127;
            else if ((seed >= 1700) && (seed < 1800))
                v = ((y+x+c+seed) & 1) ? -128 : 127;
            else
                v = ((y*3 + x*5 + c*7 + seed*11) % 7) - 3;
            tb_input_pattern = v;
        end
    endfunction

    function automatic logic signed [7:0] tb_weight_pattern(
        input integer ic, input integer kh, input integer kw,
        input integer oc, input integer seed
    );
        integer v;
        begin
            // Unit weights for V6 P-select oracle: result(P) = x - 16.
            if (seed == 9040)
                // Distinguish all eight C2 OC lanes as well as IC requests.
                v = ((ic*11+kh*7+kw*13+oc*3) % 31) - 15;
            else if ((seed >= 60024) && (seed <= 60028))
                v = 1;
            else if ((seed >= 9000) && (seed < 9100))
                v = 1;
            else if ((seed >= 1900) && (seed < 2000))
                v = -128;
            else if ((seed >= 1800) && (seed < 1900))
                v = 127;
            else if ((seed >= 1700) && (seed < 1800))
                v = ((ic+kh+kw+oc+seed) & 1) ? -128 : 127;
            else
                v = ((ic*3 + kh*5 + kw*7 + oc*2 + seed*13) % 5) - 2;
            tb_weight_pattern = v;
        end
    endfunction

    function automatic logic signed [7:0] tb_sat8(input longint signed value);
        begin
            if (value > 127) tb_sat8 = 8'sd127;
            else if (value < -128) tb_sat8 = -8'sd128;
            else tb_sat8 = value[7:0];
        end
    endfunction

    function automatic logic signed [7:0] tb_requant_ref(
        input logic signed [31:0] psum,
        input logic signed [31:0] bias,
        input logic signed [31:0] mul,
        input logic [5:0] shift
    );
        logic signed [32:0] sum_v;
        logic signed [64:0] prod_v;
        logic signed [64:0] abs_v;
        logic signed [64:0] offset_v;
        logic signed [64:0] rounded_v;
        logic signed [64:0] scaled_v;
        begin
            // Match the RTL width contract exactly: 33-bit Bias Add and
            // 65-bit signed product. longint is only 64 bits and can hide
            // overflow precisely in the V8 arithmetic-extreme cases.
            sum_v = {psum[31], psum} + {bias[31], bias};
            prod_v = sum_v * $signed(mul);

            if (shift == 0) begin
                scaled_v = prod_v;
            end else begin
                abs_v = (prod_v < 0) ? -prod_v : prod_v;
                offset_v = 65'sd1 <<< (shift-1);
                rounded_v = (abs_v + offset_v) >>> shift;
                scaled_v = (prod_v < 0) ? -rounded_v : rounded_v;
            end

            if (scaled_v > 65'sd127)
                tb_requant_ref = 8'sd127;
            else if (scaled_v < -65'sd128)
                tb_requant_ref = -8'sd128;
            else
                tb_requant_ref = scaled_v[7:0];
        end
    endfunction

    task tb_mem_write_byte(input integer byte_addr, input logic [7:0] value);
        integer wi;
        integer lane;
        logic [31:0] word_v;
        begin
            wi = byte_addr >> 2;
            lane = byte_addr & 3;
            word_v = u_dsram_model.mem[wi];
            case (lane)
                0: word_v[7:0]   = value;
                1: word_v[15:8]  = value;
                2: word_v[23:16] = value;
                3: word_v[31:24] = value;
            endcase
            u_dsram_model.mem[wi] = word_v;
        end
    endtask

    task tb_mem_clear;
        integer wi;
        begin
            for (wi=0; wi<65536; wi=wi+1)
                u_dsram_model.mem[wi] = 32'd0;
        end
    endtask

    task tb_reset_clean;
        begin
            release_all_stage_done();
            dsram_arready_enable = 1'b1;
            dsram_awready_enable = 1'b1;
            dsram_wready_enable = 1'b1;
            dsram_rvalid_enable = 1'b1;
            dsram_random_r_gaps = 1'b0;
            dsram_random_w_stalls = 1'b0;
            u_reset_driver.assert_reset(5);
            u_reset_driver.release_reset();
            repeat (3) @(negedge clk);
        end
    endtask

    // ------------------------------------------------------------
    // V3: actual AddrGen and Buffer ports/storage
    // ------------------------------------------------------------

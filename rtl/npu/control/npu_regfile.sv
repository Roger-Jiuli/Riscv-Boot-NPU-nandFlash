`include "../npu_defs.svh"

module npu_regfile (

    input  logic        clk,
    input  logic        rst_n,

    // ========================================================
    // CPU MMIO Slave Interface
    // ========================================================

    input  logic        mmio_read,
    input  logic        mmio_write,

    input  logic [11:0] mmio_addr,

    input  logic [31:0] mmio_wdata,
    input  logic [3:0]  mmio_wstrb,

    output logic [31:0] mmio_rdata,
    output logic        mmio_ready,


    // ========================================================
    // NPU Runtime Status / Command Acceptance
    // ========================================================

    input  logic        npu_busy,
    input  logic        npu_done,

    // Controller can accept a new START command only when
    // this signal is asserted.
    input  logic        npu_start_ready,


    // ========================================================
    // Command
    // ========================================================

    output logic        start_pulse,


    // ========================================================
    // Configuration Outputs
    // ========================================================

    output logic        cfg_weight_residency_en,
    output logic        cfg_input_rgb888_en,

    output logic [31:0] cfg_input_base,
    output logic [31:0] cfg_weight_base,
    output logic [31:0] cfg_bias_base,
    output logic [31:0] cfg_output_base,

    output logic [15:0] cfg_input_h,
    output logic [15:0] cfg_input_w,
    output logic [15:0] cfg_input_c,

    output logic [15:0] cfg_output_h,
    output logic [15:0] cfg_output_w,
    output logic [15:0] cfg_output_c,

    output logic [7:0]  cfg_kernel_h,
    output logic [7:0]  cfg_kernel_w,

    output logic [7:0]  cfg_stride_h,
    output logic [7:0]  cfg_stride_w,

    output logic [7:0]  cfg_pad_h,
    output logic [7:0]  cfg_pad_w,

    output logic [15:0] cfg_p_tile_h,
    output logic [15:0] cfg_p_tile_w,

    output logic signed [31:0] cfg_requant_mul,
    output logic        [5:0]  cfg_requant_shift
);


    // ========================================================
    // Internal Programming Registers
    // ========================================================

    logic [31:0] mode_reg;

    logic [31:0] input_base_reg;
    logic [31:0] weight_base_reg;
    logic [31:0] bias_base_reg;
    logic [31:0] output_base_reg;

    logic [31:0] input_hw_reg;
    logic [31:0] input_c_reg;

    logic [31:0] output_hw_reg;
    logic [31:0] output_c_reg;

    logic [31:0] kernel_reg;
    logic [31:0] stride_reg;
    logic [31:0] padding_reg;

    logic [31:0] p_tile_reg;

    logic [31:0] requant_mul_reg;
    logic [31:0] requant_shift_reg;


    // ========================================================
    // Configuration Decode
    // ========================================================

    assign cfg_weight_residency_en =
        mode_reg[`NPU_MODE_WEIGHT_RESIDENCY_BIT];

    assign cfg_input_rgb888_en =
        mode_reg[`NPU_MODE_INPUT_RGB888_BIT];


    assign cfg_input_base =
        input_base_reg;

    assign cfg_weight_base =
        weight_base_reg;

    assign cfg_bias_base =
        bias_base_reg;

    assign cfg_output_base =
        output_base_reg;


    assign cfg_input_h =
        input_hw_reg[31:16];

    assign cfg_input_w =
        input_hw_reg[15:0];

    assign cfg_input_c =
        input_c_reg[15:0];


    assign cfg_output_h =
        output_hw_reg[31:16];

    assign cfg_output_w =
        output_hw_reg[15:0];

    assign cfg_output_c =
        output_c_reg[15:0];


    assign cfg_kernel_h =
        kernel_reg[15:8];

    assign cfg_kernel_w =
        kernel_reg[7:0];


    assign cfg_stride_h =
        stride_reg[15:8];

    assign cfg_stride_w =
        stride_reg[7:0];


    assign cfg_pad_h =
        padding_reg[15:8];

    assign cfg_pad_w =
        padding_reg[7:0];


    assign cfg_p_tile_h =
        p_tile_reg[31:16];

    assign cfg_p_tile_w =
        p_tile_reg[15:0];


    assign cfg_requant_mul =
        $signed(requant_mul_reg);

    assign cfg_requant_shift =
        requant_shift_reg[5:0];


    // ========================================================
    // Byte Write Helper
    //
    // MMIO supports SB / SH / SW.
    // ========================================================

    function automatic [31:0] apply_wstrb;

        input [31:0] old_data;
        input [31:0] new_data;
        input [3:0]  wstrb;

        begin

            apply_wstrb = old_data;

            if (wstrb[0])
                apply_wstrb[7:0] =
                    new_data[7:0];

            if (wstrb[1])
                apply_wstrb[15:8] =
                    new_data[15:8];

            if (wstrb[2])
                apply_wstrb[23:16] =
                    new_data[23:16];

            if (wstrb[3])
                apply_wstrb[31:24] =
                    new_data[31:24];

        end

    endfunction


    // ========================================================
    // START Command
    //
    // CTRL[0] is a command bit, not a stored register bit.
    //
    // START is accepted only when:
    //
    //     CTRL write
    //     && byte lane 0 valid
    //     && CTRL.START == 1
    //     && npu_start_ready
    //
    // We deliberately do NOT use !npu_busy here.
    //
    // "busy" and "command acceptance" are different protocol
    // concepts.
    // ========================================================

    always_ff @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            start_pulse <= 1'b0;

        end

        else begin

            start_pulse <= 1'b0;

            if (
                mmio_write
                &&
                (mmio_addr == `NPU_REG_CTRL)
                &&
                mmio_wstrb[0]
                &&
                mmio_wdata[`NPU_CTRL_START_BIT]
                &&
                npu_start_ready
            ) begin

                start_pulse <= 1'b1;

            end

        end

    end


    // ========================================================
    // Programming Register Write
    // ========================================================

    always_ff @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            mode_reg <= 32'b0;

            input_base_reg  <= 32'b0;
            weight_base_reg <= 32'b0;
            bias_base_reg   <= 32'b0;
            output_base_reg <= 32'b0;

            input_hw_reg <= 32'b0;
            input_c_reg  <= 32'b0;

            output_hw_reg <= 32'b0;
            output_c_reg  <= 32'b0;

            kernel_reg  <= 32'b0;
            stride_reg  <= 32'b0;
            padding_reg <= 32'b0;

            p_tile_reg <= 32'b0;

            requant_mul_reg   <= 32'b0;
            requant_shift_reg <= 32'b0;

        end

        else if (mmio_write) begin

            case (mmio_addr)

                `NPU_REG_MODE: begin
                    mode_reg <= apply_wstrb(
                        mode_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                `NPU_REG_INPUT_BASE: begin
                    input_base_reg <= apply_wstrb(
                        input_base_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                `NPU_REG_WEIGHT_BASE: begin
                    weight_base_reg <= apply_wstrb(
                        weight_base_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                `NPU_REG_BIAS_BASE: begin
                    bias_base_reg <= apply_wstrb(
                        bias_base_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                `NPU_REG_OUTPUT_BASE: begin
                    output_base_reg <= apply_wstrb(
                        output_base_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                `NPU_REG_INPUT_HW: begin
                    input_hw_reg <= apply_wstrb(
                        input_hw_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                `NPU_REG_INPUT_C: begin
                    input_c_reg <= apply_wstrb(
                        input_c_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                `NPU_REG_OUTPUT_HW: begin
                    output_hw_reg <= apply_wstrb(
                        output_hw_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                `NPU_REG_OUTPUT_C: begin
                    output_c_reg <= apply_wstrb(
                        output_c_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                `NPU_REG_KERNEL: begin
                    kernel_reg <= apply_wstrb(
                        kernel_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                `NPU_REG_STRIDE: begin
                    stride_reg <= apply_wstrb(
                        stride_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                `NPU_REG_PADDING: begin
                    padding_reg <= apply_wstrb(
                        padding_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                `NPU_REG_P_TILE: begin
                    p_tile_reg <= apply_wstrb(
                        p_tile_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                `NPU_REG_REQUANT_MUL: begin
                    requant_mul_reg <= apply_wstrb(
                        requant_mul_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                `NPU_REG_REQUANT_SHIFT: begin
                    requant_shift_reg <= apply_wstrb(
                        requant_shift_reg,
                        mmio_wdata,
                        mmio_wstrb
                    );
                end


                default: begin
                    // No register write.
                end

            endcase

        end

    end


    // ========================================================
    // MMIO Read
    // ========================================================

    always_comb begin

        mmio_rdata = 32'b0;

        case (mmio_addr)

            `NPU_REG_CTRL: begin

                // START is a write command.
                mmio_rdata = 32'b0;

            end


            `NPU_REG_STATUS: begin

                mmio_rdata = 32'b0;

                mmio_rdata[`NPU_STATUS_BUSY_BIT] =
                    npu_busy;

                mmio_rdata[`NPU_STATUS_DONE_BIT] =
                    npu_done;

            end


            `NPU_REG_MODE: begin
                mmio_rdata = mode_reg;
            end


            `NPU_REG_INPUT_BASE: begin
                mmio_rdata = input_base_reg;
            end


            `NPU_REG_WEIGHT_BASE: begin
                mmio_rdata = weight_base_reg;
            end


            `NPU_REG_BIAS_BASE: begin
                mmio_rdata = bias_base_reg;
            end


            `NPU_REG_OUTPUT_BASE: begin
                mmio_rdata = output_base_reg;
            end


            `NPU_REG_INPUT_HW: begin
                mmio_rdata = input_hw_reg;
            end


            `NPU_REG_INPUT_C: begin
                mmio_rdata = input_c_reg;
            end


            `NPU_REG_OUTPUT_HW: begin
                mmio_rdata = output_hw_reg;
            end


            `NPU_REG_OUTPUT_C: begin
                mmio_rdata = output_c_reg;
            end


            `NPU_REG_KERNEL: begin
                mmio_rdata = kernel_reg;
            end


            `NPU_REG_STRIDE: begin
                mmio_rdata = stride_reg;
            end


            `NPU_REG_PADDING: begin
                mmio_rdata = padding_reg;
            end


            `NPU_REG_P_TILE: begin
                mmio_rdata = p_tile_reg;
            end


            `NPU_REG_REQUANT_MUL: begin
                mmio_rdata = requant_mul_reg;
            end


            `NPU_REG_REQUANT_SHIFT: begin
                mmio_rdata = requant_shift_reg;
            end


            default: begin
                mmio_rdata = 32'b0;
            end

        endcase

    end


    // ========================================================
    // MMIO Completion
    //
    // Register file itself is zero-wait-state.
    // ========================================================

    always_comb begin

        mmio_ready = mmio_read || mmio_write;

    end


endmodule
`include "npu_defs.svh"
// NPU integration top: no controller or buffer microarchitecture is changed.
module npu_top (
    input  logic        clk,
    input  logic        rst_n,

    // CPU D-interconnect -> NPU MMIO register slave
    input  logic        mmio_read,
    input  logic        mmio_write,
    input  logic [11:0] mmio_addr,
    input  logic [31:0] mmio_wdata,
    input  logic [3:0]  mmio_wstrb,
    output logic [31:0] mmio_rdata,
    output logic        mmio_ready,

    // NPU -> DSRAM Port B: independent read command / read data channel
    // Length is the NUMBER of 32-bit beats (NOT AXI len-minus-one).
    output logic        mem_arvalid,
    input  logic        mem_arready,
    output logic [31:0] mem_araddr,
    output logic [15:0] mem_arlen,
    input  logic        mem_rvalid,
    output logic        mem_rready,
    input  logic [31:0] mem_rdata,
    input  logic        mem_rlast,

    // NPU -> DSRAM Port B: independent write command / write data channel
    output logic        mem_awvalid,
    input  logic        mem_awready,
    output logic [31:0] mem_awaddr,
    output logic [15:0] mem_awlen,
    output logic        mem_wvalid,
    input  logic        mem_wready,
    output logic [31:0] mem_wdata,
    output logic [3:0]  mem_wstrb,
    output logic        mem_wlast
);

    // Internal inter-module signals
    logic npu_busy;
    logic npu_done;
    logic npu_start_ready;
    logic start_pulse;
    logic cfg_weight_residency_en;
    logic cfg_input_rgb888_en;
    logic [31:0] cfg_input_base;
    logic [31:0] cfg_weight_base;
    logic [31:0] cfg_bias_base;
    logic [31:0] cfg_output_base;
    logic [15:0] cfg_input_h;
    logic [15:0] cfg_input_w;
    logic [15:0] cfg_input_c;
    logic [15:0] cfg_output_h;
    logic [15:0] cfg_output_w;
    logic [15:0] cfg_output_c;
    logic [7:0] cfg_kernel_h;
    logic [7:0] cfg_kernel_w;
    logic [7:0] cfg_stride_h;
    logic [7:0] cfg_stride_w;
    logic [7:0] cfg_pad_h;
    logic [7:0] cfg_pad_w;
    logic [15:0] cfg_p_tile_h;
    logic [15:0] cfg_p_tile_w;
    logic signed [31:0] cfg_requant_mul;
    logic [5:0] cfg_requant_shift;
    logic run_weight_residency_en;
    logic run_input_rgb888_en;
    logic [31:0] run_input_base;
    logic [31:0] run_weight_base;
    logic [31:0] run_bias_base;
    logic [31:0] run_output_base;
    logic [15:0] run_input_h;
    logic [15:0] run_input_w;
    logic [15:0] run_input_c;
    logic [15:0] run_output_h;
    logic [15:0] run_output_w;
    logic [15:0] run_output_c;
    logic [7:0] run_kernel_h;
    logic [7:0] run_kernel_w;
    logic [7:0] run_stride_h;
    logic [7:0] run_stride_w;
    logic [7:0] run_pad_h;
    logic [7:0] run_pad_w;
    logic [15:0] run_p_tile_h;
    logic [15:0] run_p_tile_w;
    logic signed [31:0] run_requant_mul;
    logic [5:0] run_requant_shift;
    logic [15:0] current_oc_base;
    logic [15:0] current_p_tile_oh;
    logic [15:0] current_p_tile_ow;
    logic [15:0] current_p_tile_h;
    logic [15:0] current_p_tile_w;
    logic [15:0] load_c_base;
    logic [15:0] compute_c_base;
    logic load_bank;
    logic compute_bank;
    logic [15:0] load_wbuf_resident_icb_base;
    logic [15:0] compute_wbuf_resident_icb_base;
    logic [`NPU_C_BLOCK-1:0] load_ic_valid_mask;
    logic [`NPU_C_BLOCK-1:0] compute_ic_valid_mask;
    logic [`NPU_OC_PARALLEL-1:0] oc_valid_mask;
    logic postprocess_obuf_bank;
    logic bias_load_start;
    logic bias_load_done;
    logic psum_clear_start;
    logic psum_clear_done;
    logic input_load_start;
    logic input_load_done;
    logic weight_load_start;
    logic weight_load_done;
    logic compute_start;
    logic compute_done;
    logic postprocess_start;
    logic postprocess_done;
    logic output_store_start;
    logic output_store_done;
    logic output_store_bank;
    logic [15:0] output_store_oc_base;
    logic [15:0] output_store_p_tile_oh;
    logic [15:0] output_store_p_tile_ow;
    logic [15:0] output_store_p_tile_h;
    logic [15:0] output_store_p_tile_w;
    logic [`NPU_OC_PARALLEL-1:0] output_store_oc_valid_mask;
    logic [15:0] input_union_row;
    logic [15:0] input_union_col;
    logic [`NPU_C_BLOCK_LOG2-1:0] weight_ic_lane;
    logic [7:0] weight_kh;
    logic [7:0] weight_kw;
    logic [`NPU_OC_PARALLEL_LOG2-1:0] weight_oc_lane;
    logic [`NPU_OC_PARALLEL_LOG2-1:0] bias_oc_lane;
    logic [15:0] store_p_row;
    logic [31:0] store_output_addr;
    logic signed [31:0] input_union_origin_h;
    logic signed [31:0] input_union_origin_w;
    logic [31:0] input_union_h;
    logic [31:0] input_union_w;
    logic input_in_bounds;
    logic [31:0] input_native_addr;
    logic [31:0] input_rgb_addr;
    logic [31:0] weight_addr;
    logic [31:0] bias_addr;
    logic [5:0] load_ibuf_bank_count [0:7];
    logic load_ibuf_half;
    logic [2:0] load_row_bank_base;
    logic [2:0] load_col_q_mod8;
    logic [2:0] load_ibuf_dst_bank;
    logic [5:0] load_ibuf_dst_addr;
    logic load_ibuf_dst_valid;
    logic [7:0] load_wbuf_dst_row;
    logic load_wbuf_dst_valid;
    logic seq_req_valid;
    logic seq_req_ready;
    logic [15:0] seq_req_p_batch_idx;
    logic [`NPU_C_BLOCK_LOG2-1:0] seq_req_ic_idx;
    logic [7:0] seq_req_kh_idx;
    logic [7:0] seq_req_kw_idx;
    logic [7:0] seq_req_kh_quot;
    logic [7:0] seq_req_kw_quot;
    logic [7:0] seq_req_kw_rem;
    logic [`NPU_P_PARALLEL-1:0] seq_req_p_valid_mask;
    logic seq_req_ic_valid;
    logic [`NPU_OC_PARALLEL-1:0] seq_req_oc_valid_mask;
    logic seq_req_ibuf_pp;
    logic seq_req_wbuf_pp;
    logic seq_req_last;
    logic meta_rpp;
    logic [2:0] meta_rgroup [0:7];
    logic       meta_rsecond [0:7];
    logic [4:0] meta_phase_base [0:7];
    logic [4:0] meta_period_base [0:7];
    logic c0_valid;
    logic c0_ibuf_pp;
    logic c0_wbuf_pp;
    logic [5:0] c0_ibuf_raddr [0:7];
    logic [7:0] c0_wbuf_raddr;
    logic [2:0] c0_lane_to_bank [0:7];
    logic [2:0] c0_ic_idx;
    logic [1:0] c0_p_batch_idx;
    logic [7:0] c0_p_valid_mask;
    logic c0_ic_valid;
    logic [7:0] c0_oc_valid_mask;
    logic c0_last;
    logic ibuf_we;
    logic ibuf_wbank;
    logic [5:0] ibuf_waddr;
    logic [31:0] ibuf_wdata;
    logic ibuf_meta_we;
    logic ibuf_meta_wpp;
    logic [2:0] ibuf_meta_wslot;
    logic [4:0] ibuf_meta_wbase [0:7];
    logic wbuf_we;
    logic wbuf_wbank;
    logic [7:0] wbuf_waddr;
    logic [7:0] wbuf_bank_we;
    logic [7:0] wbuf_wdata [0:7];
    logic bbuf_we;
    logic [`NPU_OC_PARALLEL_LOG2-1:0] bbuf_waddr;
    logic [31:0] bbuf_wdata;
    logic obuf_re;
    logic obuf_rbank;
    logic [15:0] obuf_raddr;
    logic obuf_rvalid;
    logic [63:0] obuf_rdata;
    logic ibuf_rd_en;
    logic ibuf_rd_pp;
    logic [5:0] ibuf_rd_addr [0:7];
    logic [31:0] ibuf_rd_data [0:7];
    logic ibuf_rd_valid;
    logic wbuf_rd_en;
    logic wbuf_rd_pp;
    logic [7:0] wbuf_rd_addr;
    logic [7:0] wbuf_rd_data [0:7];
    logic wbuf_rd_valid;
    logic signed [31:0] bias_data [0:`NPU_OC_PARALLEL-1];
    logic c3_commit_valid;
    logic c3_last_commit;
    logic [31:0] c1_ibuf_data [0:7];
    logic [7:0] c1_wbuf_data [0:7];
    logic c1_valid;
    logic [2:0] c1_lane_to_bank [0:7];
    logic [2:0] c1_ic_idx;
    logic [1:0] c1_p_batch_idx;
    logic [`NPU_P_PARALLEL-1:0] c1_p_valid_mask;
    logic c1_ic_valid;
    logic [`NPU_OC_PARALLEL-1:0] c1_oc_valid_mask;
    logic c1_last;
    logic signed [7:0] c2_input [0:7];
    logic signed [7:0] c2_weight [0:7];
    logic c2_valid;
    logic [1:0] c2_p_batch_idx;
    logic [`NPU_P_PARALLEL-1:0] c2_p_valid_mask;
    logic c2_ic_valid;
    logic [`NPU_OC_PARALLEL-1:0] c2_oc_valid_mask;
    logic c2_last;
    logic [2:0] post_p_lane;
    logic [1:0] post_p_batch_idx;
    logic signed [31:0] post_psum [0:7];
    logic obuf_we;
    logic obuf_wbank;
    logic [4:0] obuf_waddr;
    logic [63:0] obuf_wdata;
    logic [15:0] obuf_waddr_ext;

    // Requant addresses only P0..P31; OBUF's legacy Memory Engine port is 16 bits.
    assign obuf_waddr_ext = {11'd0, obuf_waddr};

    // PE clears PSUM on the clock edge at the end of MAIN_PSUM_CLEAR.
    // A combinational acknowledgement makes Controller advance at that same edge.
    assign psum_clear_done = psum_clear_start;

    // ---- npu_regfile ----
    npu_regfile u_npu_regfile (
        .clk(clk),
        .rst_n(rst_n),
        .mmio_read(mmio_read),
        .mmio_write(mmio_write),
        .mmio_addr(mmio_addr),
        .mmio_wdata(mmio_wdata),
        .mmio_wstrb(mmio_wstrb),
        .mmio_rdata(mmio_rdata),
        .mmio_ready(mmio_ready),
        .npu_busy(npu_busy),
        .npu_done(npu_done),
        .npu_start_ready(npu_start_ready),
        .start_pulse(start_pulse),
        .cfg_weight_residency_en(cfg_weight_residency_en),
        .cfg_input_rgb888_en(cfg_input_rgb888_en),
        .cfg_input_base(cfg_input_base),
        .cfg_weight_base(cfg_weight_base),
        .cfg_bias_base(cfg_bias_base),
        .cfg_output_base(cfg_output_base),
        .cfg_input_h(cfg_input_h),
        .cfg_input_w(cfg_input_w),
        .cfg_input_c(cfg_input_c),
        .cfg_output_h(cfg_output_h),
        .cfg_output_w(cfg_output_w),
        .cfg_output_c(cfg_output_c),
        .cfg_kernel_h(cfg_kernel_h),
        .cfg_kernel_w(cfg_kernel_w),
        .cfg_stride_h(cfg_stride_h),
        .cfg_stride_w(cfg_stride_w),
        .cfg_pad_h(cfg_pad_h),
        .cfg_pad_w(cfg_pad_w),
        .cfg_p_tile_h(cfg_p_tile_h),
        .cfg_p_tile_w(cfg_p_tile_w),
        .cfg_requant_mul(cfg_requant_mul),
        .cfg_requant_shift(cfg_requant_shift)
    );

    // ---- npu_controller ----
    npu_controller u_npu_controller (
        .clk(clk),
        .rst_n(rst_n),
        .start_pulse(start_pulse),
        .npu_start_ready(npu_start_ready),
        .cfg_weight_residency_en(cfg_weight_residency_en),
        .cfg_input_rgb888_en(cfg_input_rgb888_en),
        .cfg_input_base(cfg_input_base),
        .cfg_weight_base(cfg_weight_base),
        .cfg_bias_base(cfg_bias_base),
        .cfg_output_base(cfg_output_base),
        .cfg_input_h(cfg_input_h),
        .cfg_input_w(cfg_input_w),
        .cfg_input_c(cfg_input_c),
        .cfg_output_h(cfg_output_h),
        .cfg_output_w(cfg_output_w),
        .cfg_output_c(cfg_output_c),
        .cfg_kernel_h(cfg_kernel_h),
        .cfg_kernel_w(cfg_kernel_w),
        .cfg_stride_h(cfg_stride_h),
        .cfg_stride_w(cfg_stride_w),
        .cfg_pad_h(cfg_pad_h),
        .cfg_pad_w(cfg_pad_w),
        .cfg_p_tile_h(cfg_p_tile_h),
        .cfg_p_tile_w(cfg_p_tile_w),
        .cfg_requant_mul(cfg_requant_mul),
        .cfg_requant_shift(cfg_requant_shift),
        .npu_busy(npu_busy),
        .npu_done(npu_done),
        .run_weight_residency_en(run_weight_residency_en),
        .run_input_rgb888_en(run_input_rgb888_en),
        .run_input_base(run_input_base),
        .run_weight_base(run_weight_base),
        .run_bias_base(run_bias_base),
        .run_output_base(run_output_base),
        .run_input_h(run_input_h),
        .run_input_w(run_input_w),
        .run_input_c(run_input_c),
        .run_output_h(run_output_h),
        .run_output_w(run_output_w),
        .run_output_c(run_output_c),
        .run_kernel_h(run_kernel_h),
        .run_kernel_w(run_kernel_w),
        .run_stride_h(run_stride_h),
        .run_stride_w(run_stride_w),
        .run_pad_h(run_pad_h),
        .run_pad_w(run_pad_w),
        .run_p_tile_h(run_p_tile_h),
        .run_p_tile_w(run_p_tile_w),
        .run_requant_mul(run_requant_mul),
        .run_requant_shift(run_requant_shift),
        .current_oc_base(current_oc_base),
        .current_p_tile_oh(current_p_tile_oh),
        .current_p_tile_ow(current_p_tile_ow),
        .current_p_tile_h(current_p_tile_h),
        .current_p_tile_w(current_p_tile_w),
        .load_c_base(load_c_base),
        .compute_c_base(compute_c_base),
        .load_bank(load_bank),
        .compute_bank(compute_bank),
        .load_wbuf_resident_icb_base(load_wbuf_resident_icb_base),
        .compute_wbuf_resident_icb_base(compute_wbuf_resident_icb_base),
        .load_ic_valid_mask(load_ic_valid_mask),
        .compute_ic_valid_mask(compute_ic_valid_mask),
        .oc_valid_mask(oc_valid_mask),
        .postprocess_obuf_bank(postprocess_obuf_bank),
        .bias_load_start(bias_load_start),
        .bias_load_done(bias_load_done),
        .psum_clear_start(psum_clear_start),
        .psum_clear_done(psum_clear_done),
        .input_load_start(input_load_start),
        .input_load_done(input_load_done),
        .weight_load_start(weight_load_start),
        .weight_load_done(weight_load_done),
        .compute_start(compute_start),
        .compute_done(compute_done),
        .postprocess_start(postprocess_start),
        .postprocess_done(postprocess_done),
        .output_store_start(output_store_start),
        .output_store_done(output_store_done),
        .output_store_bank(output_store_bank),
        .output_store_oc_base(output_store_oc_base),
        .output_store_p_tile_oh(output_store_p_tile_oh),
        .output_store_p_tile_ow(output_store_p_tile_ow),
        .output_store_p_tile_h(output_store_p_tile_h),
        .output_store_p_tile_w(output_store_p_tile_w),
        .output_store_oc_valid_mask(output_store_oc_valid_mask)
    );

    // ---- npu_addr_gen ----
    npu_addr_gen u_npu_addr_gen (
        .clk(clk),
        .rst_n(rst_n),
        .run_input_rgb888_en(run_input_rgb888_en),
        .run_input_base(run_input_base),
        .run_weight_base(run_weight_base),
        .run_bias_base(run_bias_base),
        .run_output_base(run_output_base),
        .run_input_h(run_input_h),
        .run_input_w(run_input_w),
        .run_input_c(run_input_c),
        .run_output_h(run_output_h),
        .run_output_w(run_output_w),
        .run_kernel_h(run_kernel_h),
        .run_kernel_w(run_kernel_w),
        .run_stride_h(run_stride_h),
        .run_stride_w(run_stride_w),
        .run_pad_h(run_pad_h),
        .run_pad_w(run_pad_w),
        .current_oc_base(current_oc_base),
        .load_c_base(load_c_base),
        .compute_c_base(compute_c_base),
        .current_p_tile_oh(current_p_tile_oh),
        .current_p_tile_ow(current_p_tile_ow),
        .current_p_tile_h(current_p_tile_h),
        .current_p_tile_w(current_p_tile_w),
        .input_load_start(input_load_start),
        .load_ibuf_pp(load_bank),
        .input_union_row(input_union_row),
        .input_union_col(input_union_col),
        .weight_ic_lane(weight_ic_lane),
        .weight_kh(weight_kh),
        .weight_kw(weight_kw),
        .weight_oc_lane(weight_oc_lane),
        .bias_oc_lane(bias_oc_lane),
        .output_p_row(16'd0),
        .output_p_col(16'd0),
        .store_oc_base(output_store_oc_base),
        .store_tile_oh(output_store_p_tile_oh),
        .store_tile_ow(output_store_p_tile_ow),
        .store_p_row(store_p_row),
        .store_output_addr(store_output_addr),
        .input_union_origin_h(input_union_origin_h),
        .input_union_origin_w(input_union_origin_w),
        .input_union_h(input_union_h),
        .input_union_w(input_union_w),
        .input_h_coord(),
        .input_w_coord(),
        .input_in_bounds(input_in_bounds),
        .input_native_addr(input_native_addr),
        .input_rgb_addr(input_rgb_addr),
        .weight_addr(weight_addr),
        .bias_addr(bias_addr),
        .output_block_addr(),
        .load_ibuf_bank_count(load_ibuf_bank_count),
        .load_ibuf_half(load_ibuf_half),
        .load_row_bank_base(load_row_bank_base),
        .load_col_q_mod8(load_col_q_mod8),
        .load_ibuf_dst_bank(load_ibuf_dst_bank),
        .load_ibuf_dst_addr(load_ibuf_dst_addr),
        .load_ibuf_dst_valid(load_ibuf_dst_valid),
        .load_wbuf_resident_icb_base(load_wbuf_resident_icb_base),
        .load_wbuf_dst_bank(),
        .load_wbuf_dst_row(load_wbuf_dst_row),
        .load_wbuf_dst_valid(load_wbuf_dst_valid),
        .req_valid(seq_req_valid),
        .req_ready(seq_req_ready),
        .req_p_batch_idx(seq_req_p_batch_idx),
        .req_ic_idx(seq_req_ic_idx),
        .req_kh_idx(seq_req_kh_idx),
        .req_kw_idx(seq_req_kw_idx),
        .req_kh_quot(seq_req_kh_quot),
        .req_kw_quot(seq_req_kw_quot),
        .req_kw_rem(seq_req_kw_rem),
        .req_p_valid_mask(seq_req_p_valid_mask),
        .req_ic_valid(seq_req_ic_valid),
        .req_oc_valid_mask(seq_req_oc_valid_mask),
        .req_ibuf_pp(seq_req_ibuf_pp),
        .req_wbuf_pp(seq_req_wbuf_pp),
        .req_last(seq_req_last),
        .compute_wbuf_resident_icb_base(compute_wbuf_resident_icb_base),
        .meta_rpp(meta_rpp),
        .meta_rgroup(meta_rgroup),
        .meta_rsecond(meta_rsecond),
        .meta_phase_base(meta_phase_base),
        .meta_period_base(meta_period_base),
        .c0_valid(c0_valid),
        .c0_ibuf_pp(c0_ibuf_pp),
        .c0_wbuf_pp(c0_wbuf_pp),
        .c0_ibuf_raddr(c0_ibuf_raddr),
        .c0_wbuf_raddr(c0_wbuf_raddr),
        .c0_lane_to_bank(c0_lane_to_bank),
        .c0_ic_idx(c0_ic_idx),
        .c0_p_batch_idx(c0_p_batch_idx),
        .c0_p_valid_mask(c0_p_valid_mask),
        .c0_ic_valid(c0_ic_valid),
        .c0_oc_valid_mask(c0_oc_valid_mask),
        .c0_last(c0_last)
    );

    // ---- npu_mem_engine ----
    npu_mem_engine u_npu_mem_engine (
        .clk(clk),
        .rst_n(rst_n),
        .bias_load_start(bias_load_start),
        .bias_load_done(bias_load_done),
        .input_load_start(input_load_start),
        .input_load_done(input_load_done),
        .weight_load_start(weight_load_start),
        .weight_load_done(weight_load_done),
        .output_store_start(output_store_start),
        .output_store_done(output_store_done),
        .run_input_rgb888_en(run_input_rgb888_en),
        .run_weight_residency_en(run_weight_residency_en),
        .run_output_base(run_output_base),
        .run_input_h(run_input_h),
        .run_input_w(run_input_w),
        .run_output_h(run_output_h),
        .run_output_w(run_output_w),
        .run_kernel_h(run_kernel_h),
        .run_kernel_w(run_kernel_w),
        .run_stride_h(run_stride_h),
        .run_stride_w(run_stride_w),
        .load_c_base(load_c_base),
        .load_bank(load_bank),
        .current_p_tile_h(current_p_tile_h),
        .current_p_tile_w(current_p_tile_w),
        .oc_valid_mask(oc_valid_mask),
        .output_store_bank(output_store_bank),
        .output_store_oc_base(output_store_oc_base),
        .output_store_p_tile_oh(output_store_p_tile_oh),
        .output_store_p_tile_ow(output_store_p_tile_ow),
        .output_store_p_tile_h(output_store_p_tile_h),
        .output_store_p_tile_w(output_store_p_tile_w),
        .output_store_oc_valid_mask(output_store_oc_valid_mask),
        .store_p_row(store_p_row),
        .store_output_addr(store_output_addr),
        .input_union_row(input_union_row),
        .input_union_col(input_union_col),
        .input_union_origin_h(input_union_origin_h),
        .input_union_origin_w(input_union_origin_w),
        .input_union_h(input_union_h),
        .input_union_w(input_union_w),
        .input_in_bounds(input_in_bounds),
        .input_native_addr(input_native_addr),
        .input_rgb_addr(input_rgb_addr),
        .weight_ic_lane(weight_ic_lane),
        .weight_kh(weight_kh),
        .weight_kw(weight_kw),
        .weight_oc_lane(weight_oc_lane),
        .weight_addr(weight_addr),
        .bias_oc_lane(bias_oc_lane),
        .bias_addr(bias_addr),
        .mem_arvalid(mem_arvalid),
        .mem_arready(mem_arready),
        .mem_araddr(mem_araddr),
        .mem_arlen(mem_arlen),
        .mem_rvalid(mem_rvalid),
        .mem_rready(mem_rready),
        .mem_rdata(mem_rdata),
        .mem_rlast(mem_rlast),
        .mem_awvalid(mem_awvalid),
        .mem_awready(mem_awready),
        .mem_awaddr(mem_awaddr),
        .mem_awlen(mem_awlen),
        .mem_wvalid(mem_wvalid),
        .mem_wready(mem_wready),
        .mem_wdata(mem_wdata),
        .mem_wstrb(mem_wstrb),
        .mem_wlast(mem_wlast),
        .ibuf_we(ibuf_we),
        .ibuf_wbank(ibuf_wbank),
        .ibuf_waddr(ibuf_waddr),
        .ibuf_wdata(ibuf_wdata),
        .load_ibuf_bank_count(load_ibuf_bank_count),
        .load_ibuf_half(load_ibuf_half),
        .load_row_bank_base(load_row_bank_base),
        .load_col_q_mod8(load_col_q_mod8),
        .ibuf_meta_we(ibuf_meta_we),
        .ibuf_meta_wpp(ibuf_meta_wpp),
        .ibuf_meta_wslot(ibuf_meta_wslot),
        .ibuf_meta_wbase(ibuf_meta_wbase),
        .load_ibuf_dst_bank(load_ibuf_dst_bank),
        .load_ibuf_dst_addr(load_ibuf_dst_addr),
        .load_ibuf_dst_valid(load_ibuf_dst_valid),
        .wbuf_we(wbuf_we),
        .wbuf_wbank(wbuf_wbank),
        .wbuf_waddr(wbuf_waddr),
        .wbuf_bank_we(wbuf_bank_we),
        .wbuf_wdata(wbuf_wdata),
        .load_wbuf_dst_row(load_wbuf_dst_row),
        .load_wbuf_dst_valid(load_wbuf_dst_valid),
        .bbuf_we(bbuf_we),
        .bbuf_waddr(bbuf_waddr),
        .bbuf_wdata(bbuf_wdata),
        .obuf_re(obuf_re),
        .obuf_rbank(obuf_rbank),
        .obuf_raddr(obuf_raddr),
        .obuf_rvalid(obuf_rvalid),
        .obuf_rdata(obuf_rdata)
    );

    // ---- input_buffer ----
    input_buffer u_input_buffer (
        .clk(clk),
        .rst_n(rst_n),
        .wr_en(ibuf_we),
        .wr_pp(ibuf_wbank),
        .wr_bank(load_ibuf_dst_bank),
        .wr_addr(ibuf_waddr),
        .wr_data(ibuf_wdata),
        .rd_en(ibuf_rd_en),
        .rd_pp(ibuf_rd_pp),
        .rd_addr(ibuf_rd_addr),
        .rd_data(ibuf_rd_data),
        .rd_valid(ibuf_rd_valid),
        .meta_we(ibuf_meta_we),
        .meta_wpp(ibuf_meta_wpp),
        .meta_wslot(ibuf_meta_wslot),
        .meta_wbase(ibuf_meta_wbase),
        .meta_rpp(meta_rpp),
        .meta_rgroup(meta_rgroup),
        .meta_rsecond(meta_rsecond),
        .meta_phase_base(meta_phase_base),
        .meta_period_base(meta_period_base)
    );

    // ---- weight_buffer ----
    weight_buffer u_weight_buffer (
        .clk(clk),
        .rst_n(rst_n),
        .wr_en(wbuf_we),
        .wr_pp(wbuf_wbank),
        .wr_addr(wbuf_waddr),
        .wr_bank_we(wbuf_bank_we),
        .wr_data(wbuf_wdata),
        .rd_en(wbuf_rd_en),
        .rd_pp(wbuf_rd_pp),
        .rd_addr(wbuf_rd_addr),
        .rd_data(wbuf_rd_data),
        .rd_valid(wbuf_rd_valid)
    );

    // ---- bias_buffer ----
    bias_buffer u_bias_buffer (
        .clk(clk),
        .rst_n(rst_n),
        .bbuf_we(bbuf_we),
        .bbuf_waddr(bbuf_waddr),
        .bbuf_wdata(bbuf_wdata),
        .bias_data(bias_data)
    );

    // ---- compute_sequencer ----
    compute_sequencer u_compute_sequencer (
        .clk(clk),
        .rst_n(rst_n),
        .compute_start(compute_start),
        .compute_start_ready(),
        .busy(),
        .compute_done(compute_done),
        .p_tile_h(current_p_tile_h),
        .p_tile_w(current_p_tile_w),
        .kernel_h(run_kernel_h),
        .kernel_w(run_kernel_w),
        .stride_h(run_stride_h),
        .stride_w(run_stride_w),
        .ic_valid_mask(compute_ic_valid_mask),
        .oc_valid_mask(oc_valid_mask),
        .ibuf_compute_pp(compute_bank),
        .wbuf_compute_pp(compute_bank),
        .req_valid(seq_req_valid),
        .req_ready(seq_req_ready),
        .req_p_batch_idx(seq_req_p_batch_idx),
        .req_ic_idx(seq_req_ic_idx),
        .req_kh_idx(seq_req_kh_idx),
        .req_kw_idx(seq_req_kw_idx),
        .req_kh_quot(seq_req_kh_quot),
        .req_kw_quot(seq_req_kw_quot),
        .req_kw_rem(seq_req_kw_rem),
        .req_p_valid_mask(seq_req_p_valid_mask),
        .req_ic_valid(seq_req_ic_valid),
        .req_oc_valid_mask(seq_req_oc_valid_mask),
        .req_ibuf_pp(seq_req_ibuf_pp),
        .req_wbuf_pp(seq_req_wbuf_pp),
        .req_last(seq_req_last),
        .c3_valid(c3_commit_valid),
        .c3_last(c3_last_commit)
    );

    // ---- compute_c1 ----
    compute_c1 u_compute_c1 (
        .clk(clk),
        .rst_n(rst_n),
        .c0_valid(c0_valid),
        .c0_ibuf_pp(c0_ibuf_pp),
        .c0_wbuf_pp(c0_wbuf_pp),
        .c0_ibuf_raddr(c0_ibuf_raddr),
        .c0_wbuf_raddr(c0_wbuf_raddr),
        .c0_lane_to_bank(c0_lane_to_bank),
        .c0_ic_idx(c0_ic_idx),
        .c0_p_batch_idx(c0_p_batch_idx),
        .c0_p_valid_mask(c0_p_valid_mask),
        .c0_ic_valid(c0_ic_valid),
        .c0_oc_valid_mask(c0_oc_valid_mask),
        .c0_last(c0_last),
        .ibuf_rd_en(ibuf_rd_en),
        .ibuf_rd_pp(ibuf_rd_pp),
        .ibuf_rd_addr(ibuf_rd_addr),
        .wbuf_rd_en(wbuf_rd_en),
        .wbuf_rd_pp(wbuf_rd_pp),
        .wbuf_rd_addr(wbuf_rd_addr),
        .ibuf_rd_data(ibuf_rd_data),
        .wbuf_rd_data(wbuf_rd_data),
        .ibuf_rd_valid(ibuf_rd_valid),
        .wbuf_rd_valid(wbuf_rd_valid),
        .c1_ibuf_data(c1_ibuf_data),
        .c1_wbuf_data(c1_wbuf_data),
        .c1_valid(c1_valid),
        .c1_lane_to_bank(c1_lane_to_bank),
        .c1_ic_idx(c1_ic_idx),
        .c1_p_batch_idx(c1_p_batch_idx),
        .c1_p_valid_mask(c1_p_valid_mask),
        .c1_ic_valid(c1_ic_valid),
        .c1_oc_valid_mask(c1_oc_valid_mask),
        .c1_last(c1_last)
    );

    // ---- data_distributor ----
    data_distributor u_data_distributor (
        .clk(clk),
        .rst_n(rst_n),
        .c1_ibuf_data(c1_ibuf_data),
        .c1_wbuf_data(c1_wbuf_data),
        .c1_valid(c1_valid),
        .c1_lane_to_bank(c1_lane_to_bank),
        .c1_ic_idx(c1_ic_idx),
        .c1_p_batch_idx(c1_p_batch_idx),
        .c1_p_valid_mask(c1_p_valid_mask),
        .c1_ic_valid(c1_ic_valid),
        .c1_oc_valid_mask(c1_oc_valid_mask),
        .c1_last(c1_last),
        .c2_input(c2_input),
        .c2_weight(c2_weight),
        .c2_valid(c2_valid),
        .c2_p_batch_idx(c2_p_batch_idx),
        .c2_p_valid_mask(c2_p_valid_mask),
        .c2_ic_valid(c2_ic_valid),
        .c2_oc_valid_mask(c2_oc_valid_mask),
        .c2_last(c2_last)
    );

    // ---- pe_array ----
    pe_array u_pe_array (
        .clk(clk),
        .rst_n(rst_n),
        .psum_clear(psum_clear_start),
        .c2_input(c2_input),
        .c2_weight(c2_weight),
        .c2_valid(c2_valid),
        .c2_p_batch_idx(c2_p_batch_idx),
        .c2_p_valid_mask(c2_p_valid_mask),
        .c2_ic_valid(c2_ic_valid),
        .c2_oc_valid_mask(c2_oc_valid_mask),
        .c2_last(c2_last),
        .c3_commit_valid(c3_commit_valid),
        .c3_last_commit(c3_last_commit),
        .post_p_lane(post_p_lane),
        .post_p_batch_idx(post_p_batch_idx),
        .post_psum(post_psum)
    );

    // ---- requant_unit ----
    requant_unit u_requant_unit (
        .clk(clk),
        .rst_n(rst_n),
        .postprocess_start(postprocess_start),
        .postprocess_done(postprocess_done),
        .postprocess_obuf_bank(postprocess_obuf_bank),
        .current_p_tile_h(current_p_tile_h),
        .current_p_tile_w(current_p_tile_w),
        .oc_valid_mask(oc_valid_mask),
        .run_requant_mul(run_requant_mul),
        .run_requant_shift(run_requant_shift),
        .post_p_batch_idx(post_p_batch_idx),
        .post_p_lane(post_p_lane),
        .post_psum(post_psum),
        .bias_data(bias_data),
        .obuf_we(obuf_we),
        .obuf_wbank(obuf_wbank),
        .obuf_waddr(obuf_waddr),
        .obuf_wdata(obuf_wdata)
    );

    // ---- output_buffer ----
    output_buffer u_output_buffer (
        .clk(clk),
        .rst_n(rst_n),
        .pp_we(obuf_we),
        .pp_wbank(obuf_wbank),
        .pp_waddr(obuf_waddr_ext),
        .pp_wdata(obuf_wdata),
        .mem_re(obuf_re),
        .mem_rbank(obuf_rbank),
        .mem_raddr(obuf_raddr),
        .mem_rvalid(obuf_rvalid),
        .mem_rdata(obuf_rdata)
    );

endmodule

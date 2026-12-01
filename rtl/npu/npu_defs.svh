`ifndef NPU_DEFS_SVH
`define NPU_DEFS_SVH


// ============================================================
// NPU Hardware Parameters
// ============================================================

`define NPU_P_PARALLEL        8
`define NPU_OC_PARALLEL       8
`define NPU_C_BLOCK           8

`define NPU_P_PARALLEL_LOG2   3
`define NPU_OC_PARALLEL_LOG2  3
`define NPU_C_BLOCK_LOG2      3

`define NPU_DATA_WIDTH        8
`define NPU_WEIGHT_WIDTH      8
`define NPU_PSUM_WIDTH        32

`define NPU_MEM_DATA_WIDTH    32

`define NPU_INPUT_BUF_BYTES   2048
`define NPU_WEIGHT_BUF_BYTES  2048


// ============================================================
// MMIO Register Offsets
//
// NPU Base Address:
//     0x4000_0000
//
// npu_regfile receives addr[11:0].
// ============================================================

`define NPU_REG_CTRL            12'h000
`define NPU_REG_STATUS          12'h004
`define NPU_REG_MODE            12'h008

`define NPU_REG_INPUT_BASE      12'h010
`define NPU_REG_WEIGHT_BASE     12'h014
`define NPU_REG_BIAS_BASE       12'h018
`define NPU_REG_OUTPUT_BASE     12'h01C

`define NPU_REG_INPUT_HW        12'h020
`define NPU_REG_INPUT_C         12'h024

`define NPU_REG_OUTPUT_HW       12'h028
`define NPU_REG_OUTPUT_C        12'h02C

`define NPU_REG_KERNEL          12'h030
`define NPU_REG_STRIDE          12'h034
`define NPU_REG_PADDING         12'h038
`define NPU_REG_P_TILE          12'h03C

`define NPU_REG_REQUANT_MUL     12'h040
`define NPU_REG_REQUANT_SHIFT   12'h044


// ============================================================
// CTRL Register
//
// 0x000 CTRL
//
// bit[0]:
//     START
//
// Write command.
// Read returns zero.
//
// START is accepted only when NPU is not busy.
// ============================================================

`define NPU_CTRL_START_BIT 0


// ============================================================
// STATUS Register
//
// 0x004 STATUS
//
// bit[0] BUSY
// bit[1] DONE
// ============================================================

`define NPU_STATUS_BUSY_BIT 0
`define NPU_STATUS_DONE_BIT 1


// ============================================================
// MODE Register
//
// 0x008 MODE
//
// bit[0] WEIGHT_RESIDENCY_EN
//
//     1:
//       Firmware requests Weight Residency.
//
//       Controller still checks WBUF capacity.
//       If the complete OC_TILE weight working set cannot fit,
//       hardware automatically falls back to Streaming.
//
//     0:
//       Streaming mode.
//
//
// bit[1] INPUT_RGB888_EN
//
//     1:
//       Input tensor memory layout is ordinary RGB888 / HWC:
//
//           [H][W][3]
//
//       Used mainly for first CNN layer.
//
//     0:
//       Input tensor uses NPU-native blocked-channel layout:
//
//           [Cb][H][W][8]
//
//       Used by intermediate feature maps.
//
//
// bit[31:2]:
//     Reserved
// ============================================================

`define NPU_MODE_WEIGHT_RESIDENCY_BIT 0
`define NPU_MODE_INPUT_RGB888_BIT     1


// ============================================================
// Controller FSM types
// ============================================================
// The current controller defines main_state_t and out_state_t locally.
// This header intentionally does not repeat those state enums.
// The former npu_mem_cmd_t and npu_state_t were unused legacy types.

`endif
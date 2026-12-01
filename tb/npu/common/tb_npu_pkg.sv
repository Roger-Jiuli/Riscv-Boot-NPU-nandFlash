`ifndef TB_NPU_PKG_SV
`define TB_NPU_PKG_SV

package tb_npu_pkg;

    parameter int TB_CLK_PERIOD_NS       = 10;
    parameter int TB_DEFAULT_TIMEOUT     = 100000;
    parameter int TB_RESET_CYCLES        = 8;
    parameter int TB_POST_RESET_CYCLES   = 16;
    parameter int TB_V1_TEST_COUNT       = 22;

    typedef struct {
        string test_id;
        string test_name;
        string procedure_name;
    } tb_test_descriptor_t;

    function automatic bit is_v1_test(input string test_id);
        case (test_id)
            "V1.1",  "V1.2",  "V1.3",  "V1.4",
            "V1.5",  "V1.6",  "V1.7",  "V1.8",
            "V1.9",  "V1.10", "V1.11", "V1.12",
            "V1.13", "V1.14", "V1.15", "V1.16",
            "V1.17", "V1.18", "V1.19", "V1.20",
            "V1.21", "V1.22": is_v1_test = 1'b1;
            default:          is_v1_test = 1'b0;
        endcase
    endfunction

endpackage

`endif

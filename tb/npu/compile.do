# Run from tb/npu.
# Override the RTL source root with environment variable NPU_RTL_ROOT if needed.
if {[info exists ::env(NPU_RTL_ROOT)]} {
    set rtl_root $::env(NPU_RTL_ROOT)
} else {
    set rtl_root "../../rtl/npu"
}

if {![file exists work]} {
    vlib work
}

set incdirs [list \
    . \
    ./tests \
    $rtl_root \
    "$rtl_root/control" \
    "$rtl_root/compute" \
    "$rtl_root/memory" \
    "$rtl_root/postprocess"]

set incopts [list]

foreach d $incdirs {
    lappend incopts "+incdir+$d"
}

vlog -sv {*}$incopts \
    "$rtl_root/control/npu_regfile.sv" \
    "$rtl_root/control/npu_controller.sv" \
    "$rtl_root/control/npu_addr_gen.sv" \
    "$rtl_root/memory/input_buffer.sv" \
    "$rtl_root/memory/weight_buffer.sv" \
    "$rtl_root/memory/bias_buffer.sv" \
    "$rtl_root/memory/output_buffer.sv" \
    "$rtl_root/compute/compute_sequencer.sv" \
    "$rtl_root/compute/compute_c1.sv" \
    "$rtl_root/compute/data_distributor.sv" \
    "$rtl_root/compute/pe.sv" \
    "$rtl_root/compute/pe_array.sv" \
    "$rtl_root/postprocess/requant_unit.sv" \
    "$rtl_root/memory/npu_mem_engine.sv" \
    "$rtl_root/memory/npu_mem_1rw_abstract.sv" \
    "$rtl_root/npu_top.sv"


# Always compile the TB with the 8 MiB DSRAM required by V8.27/V8.28.
# The RTL compilation above remains unchanged. No environment variable is needed.
vlog -sv +define+TB_LARGE_E2E_MEM +incdir+. +incdir+$rtl_root \
    ./common/tb_npu_pkg.sv \
    ./drivers/tb_reset_driver.sv \
    ./drivers/tb_mmio_driver.sv \
    ./models/tb_dsram_model.sv \
    ./checkers/tb_protocol_monitor.sv \
    ./checkers/tb_mmio_monitor.sv \
    ./assertions/tb_control_assertions.sv \
    ./top/tb_npu_top.sv

echo "Compile command completed. No simulation was started."

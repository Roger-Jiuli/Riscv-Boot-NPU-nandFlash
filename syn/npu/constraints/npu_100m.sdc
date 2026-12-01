# NPU block-level baseline, consistent with CPU's cpu.sdc (100 MHz).
# Clock = 10 ns; setup uncertainty = 1 ns; IO in/out delays = 1 ns.
# IO assumptions are provisional, NOT a signed-off SoC interface budget.
create_clock -name clk -period 10.000 -waveform {0.000 5.000} [get_ports clk]
set_clock_uncertainty -setup 1.000 [get_clocks clk]

set DATA_INPUTS [remove_from_collection [all_inputs] [get_ports {clk rst_n}]]
set_input_delay -clock clk 1.000 $DATA_INPUTS
set_output_delay -clock clk 1.000 [all_outputs]

# Asynchronous reset is not treated as synchronous functional data input.
# Reset recovery/removal and DFT constraints require a dedicated signoff stage.
set_false_path -from [get_ports rst_n]

onerror {resume}
quietly WaveActivateNextPane {} 0
add wave -noupdate /i_subsystem_tb/clk
add wave -noupdate /i_subsystem_tb/rst_n
add wave -noupdate -radix hexadecimal /i_subsystem_tb/bootrom_addr
add wave -noupdate /i_subsystem_tb/bootrom_en
add wave -noupdate -radix hexadecimal /i_subsystem_tb/bootrom_rdata
add wave -noupdate /i_subsystem_tb/error_count
add wave -noupdate -radix hexadecimal /i_subsystem_tb/imem_addr
add wave -noupdate /i_subsystem_tb/imem_en
add wave -noupdate -radix hexadecimal /i_subsystem_tb/imem_rdata
add wave -noupdate -radix hexadecimal /i_subsystem_tb/isram_addr
add wave -noupdate /i_subsystem_tb/isram_en
add wave -noupdate -radix hexadecimal /i_subsystem_tb/isram_rdata
add wave -noupdate -radix hexadecimal /i_subsystem_tb/isram_w_addr
add wave -noupdate -radix hexadecimal /i_subsystem_tb/isram_w_data
add wave -noupdate /i_subsystem_tb/isram_w_en
add wave -noupdate /i_subsystem_tb/isram_w_strb
add wave -noupdate -color {Medium Spring Green} -radix hexadecimal /i_subsystem_tb/u_i_interconnect/imem_addr
add wave -noupdate -color {Medium Spring Green} /i_subsystem_tb/u_i_interconnect/imem_en
add wave -noupdate -color {Medium Spring Green} -radix hexadecimal /i_subsystem_tb/u_i_interconnect/imem_rdata
add wave -noupdate /i_subsystem_tb/u_i_interconnect/resp_sel
add wave -noupdate -color Coral -radix hexadecimal /i_subsystem_tb/u_i_interconnect/bootrom_addr
add wave -noupdate -color Coral /i_subsystem_tb/u_i_interconnect/bootrom_en
add wave -noupdate -color Coral -radix hexadecimal /i_subsystem_tb/u_i_interconnect/bootrom_rdata
add wave -noupdate -color Coral /i_subsystem_tb/u_i_interconnect/bootrom_sel
add wave -noupdate -color Cyan -radix hexadecimal /i_subsystem_tb/u_i_interconnect/isram_addr
add wave -noupdate -color Cyan /i_subsystem_tb/u_i_interconnect/isram_en
add wave -noupdate -color Cyan -radix hexadecimal /i_subsystem_tb/u_i_interconnect/isram_rdata
add wave -noupdate -color Cyan /i_subsystem_tb/u_i_interconnect/isram_sel
TreeUpdate [SetDefaultTree]
WaveRestoreCursors {{Cursor 1} {115128 ps} 0}
quietly wave cursor active 1
configure wave -namecolwidth 294
configure wave -valuecolwidth 100
configure wave -justifyvalue left
configure wave -signalnamewidth 0
configure wave -snapdistance 10
configure wave -datasetprefix 0
configure wave -rowmargin 4
configure wave -childrowmargin 2
configure wave -gridoffset 0
configure wave -gridperiod 1
configure wave -griddelta 40
configure wave -timeline 0
configure wave -timelineunits ps
update
WaveRestoreZoom {0 ps} {142800 ps}

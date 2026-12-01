onerror {resume}
quietly WaveActivateNextPane {} 0
add wave -noupdate /i_interconnect_tb/clk
add wave -noupdate /i_interconnect_tb/rst_n
add wave -noupdate -radix hexadecimal /i_interconnect_tb/imem_addr
add wave -noupdate /i_interconnect_tb/imem_en
add wave -noupdate -radix hexadecimal /i_interconnect_tb/imem_rdata
add wave -noupdate -color Cyan -radix hexadecimal /i_interconnect_tb/bootrom_addr
add wave -noupdate -color Cyan /i_interconnect_tb/bootrom_en
add wave -noupdate -color Cyan -radix hexadecimal /i_interconnect_tb/bootrom_rdata
add wave -noupdate -color Plum -radix hexadecimal /i_interconnect_tb/isram_addr
add wave -noupdate -color Plum /i_interconnect_tb/isram_en
add wave -noupdate -color Plum -radix hexadecimal /i_interconnect_tb/isram_rdata
add wave -noupdate /i_interconnect_tb/error_count
TreeUpdate [SetDefaultTree]
WaveRestoreCursors {{Cursor 1} {19885 ps} 0}
quietly wave cursor active 1
configure wave -namecolwidth 235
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
WaveRestoreZoom {0 ps} {111300 ps}

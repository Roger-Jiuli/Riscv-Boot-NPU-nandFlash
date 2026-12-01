# Same standard-cell setup as syn/rv32i_cpu/scripts/setup.tcl.
# Override library directory without editing RTL or this file:
#   export SMIC13_LIB_DIR=/home/design/pdk/smic13/STD/Synopsys
if {[info exists ::env(SMIC13_LIB_DIR)] && $::env(SMIC13_LIB_DIR) ne ""} {
    set lib_dir $::env(SMIC13_LIB_DIR)
} else {
    set lib_dir "/home/design/pdk/smic13/STD/Synopsys"
}
set lib_file [file join $lib_dir smic13_tt.db]
if {![file exists $lib_file]} {
    error "Missing SMIC130 Liberty .db: $lib_file (set SMIC13_LIB_DIR)"
}
set_app_var search_path [concat $search_path [list $lib_dir]]
set_app_var target_library [list smic13_tt.db]
set_app_var link_library [concat [list "*"] $target_library]
echo "[format {SMIC13 TT library: %s} $lib_file]"

# Technology-mapped AXI3 interconnect experiment; no endpoint models.
set root $env(AXI3_ROOT)
set out $env(AXI3_OUT)
set libdir /usr/local/packages/FreePDK45/osu_soc/lib/files
set_app_var search_path [concat [list $root $libdir] $search_path]
set_app_var target_library [list $libdir/gscl45nm.db]
set_app_var link_library [concat [list *] $target_library]
set_app_var alib_library_analysis_path $out/alib
file mkdir $out/work
file mkdir $out/alib
define_design_lib WORK -path $out/work
set sources {}
set fp [open $root/rtl/files.f r]
foreach line [split [read $fp] \n] {
  set line [string trim $line]
  if {$line ne "" && ![string match *axi3_if.sv $line] && ![string match *axi_interconnect_if_top.sv $line]} {
    lappend sources $root/$line
  }
}
close $fp
set defines {SYNTHESIS}
if {[info exists env(AXI3_MAX_BEATS)]} {lappend defines AXI3_MAX_BURST_BEATS=$env(AXI3_MAX_BEATS)}
if {[info exists env(AXI3_ARCH_PROFILE)]} {lappend defines AXI3_ARCH_PROFILE=$env(AXI3_ARCH_PROFILE)}
analyze -format sverilog -define $defines $sources
elaborate axi_interconnect_top
current_design axi_interconnect_top
if {![link]} {error "Unresolved synthesis design"}
uniquify
# These library cells specify zero allowable output load; keep the source library intact.
set_dont_use [get_lib_cells {gscl45nm/AOI21X1 gscl45nm/AOI22X1 gscl45nm/DFFSR gscl45nm/NAND2X1 gscl45nm/NAND3X1 gscl45nm/NOR2X1 gscl45nm/TBUFX1}]
set period 5.0
if {[info exists env(AXI3_CLOCK_NS)]} {set period $env(AXI3_CLOCK_NS)}
create_clock -name clk -period $period [get_ports clk]
set_clock_uncertainty 0.05 [get_clocks clk]
set_clock_transition 0.05 [get_clocks clk]
set data_inputs [remove_from_collection [all_inputs] [get_ports clk]]
set_input_delay 0.2 -clock clk $data_inputs
set_output_delay 0.2 -clock clk [all_outputs]
set_driving_cell -lib_cell BUFX2 $data_inputs
set_load 0.005 [all_outputs]
set_fix_multiple_port_nets -all -buffer_constants
redirect $out/check_before.rpt {check_design}
redirect $out/library.rpt {report_lib gscl45nm}
compile -ungroup_all -map_effort high
change_names -rules verilog -hierarchy
redirect $out/check_design.rpt {check_design}
redirect $out/check_timing.rpt {check_timing}
redirect $out/area.rpt {report_area -hierarchy}
redirect $out/timing.rpt {report_timing -delay_type max -max_paths 20 -nworst 2 -transition_time -capacitance}
redirect $out/hold.rpt {report_timing -delay_type min -max_paths 10}
redirect $out/constraints.rpt {report_constraint -all_violators}
redirect $out/resources.rpt {report_resources -hierarchy}
write -format verilog -hierarchy -output $out/mapped.v
write -format ddc -hierarchy -output $out/mapped.ddc
write_sdc $out/mapped.sdc
puts "AXI3_SYNTHESIS_COMPLETE"
quit

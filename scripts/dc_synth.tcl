# Design Compiler flow for axi_interconnect_top. Normally driven by
# scripts/run_dc.py, which sets these environment variables and runs dc_shell
# from inside the per-flow report directory:
#   RTL_ROOT    repo root
#   DC_OUT      directory for reports (default: current directory)
#   DC_LIB      standard-cell .db
#   DC_MODE     compile | compile_ultra
#   CLK_PERIOD  clock period in ns
#   N_PATHS     number of worst timing paths to report
#   IO_DELAY_FRAC  input/output delay as a fraction of the clock period

proc env_or {name default} {
  if {[info exists ::env($name)] && $::env($name) ne ""} { return $::env($name) }
  return $default
}

set ROOT       [env_or RTL_ROOT [pwd]]
set OUT        [env_or DC_OUT [pwd]]
set LIB        [env_or DC_LIB /home/ecelrc/students/myang3/vlsi1_24/lab3/gscl45nm.db]
set MODE       [env_or DC_MODE compile_ultra]
set CLK_PERIOD [env_or CLK_PERIOD 10.0]
set N_PATHS    [env_or N_PATHS 5]
set IO_FRAC    [env_or IO_DELAY_FRAC 0.2]
set TOP        axi_interconnect_top

file mkdir $OUT/work
define_design_lib WORK -path $OUT/work

set_app_var search_path       [list . $ROOT/rtl $ROOT/rtl/common]
set_app_var target_library    [list $LIB]
set_app_var link_library      [list * $LIB]
set_app_var synthetic_library [list]

# Compile order comes from rtl/files.f. The SystemVerilog interface and its
# wrapper top are not part of axi_interconnect_top's hierarchy.
set RTL {}
set fh [open $ROOT/rtl/files.f r]
foreach f [split [read $fh] "\n"] {
  set f [string trim $f]
  if {$f eq "" || [string match "#*" $f] || [string match "//*" $f]} { continue }
  if {[file tail $f] in {axi3_if.sv axi_interconnect_if_top.sv}} { continue }
  lappend RTL $ROOT/$f
}
close $fh

if {![analyze -format sverilog -define SYNTHESIS $RTL]} { puts "DC_FLOW_ERROR: analyze failed"; exit 1 }
if {![elaborate $TOP]} { puts "DC_FLOW_ERROR: elaborate failed"; exit 1 }
current_design $TOP
if {![link]} { puts "DC_FLOW_ERROR: link failed"; exit 1 }
check_design > $OUT/check_design.rpt

# Constraints
create_clock -name clk -period $CLK_PERIOD [get_ports clk]
# Reset is treated as ideal (not buffered/timed). Do not use
# set_dont_touch_network here: it propagates dont_touch through the reset logic,
# which blocks sizing of those nets and shows up as max-capacitance violations.
set_ideal_network [get_ports rst_n]
set in_ports [remove_from_collection [all_inputs] [get_ports {clk rst_n}]]
set_input_delay  [expr {$IO_FRAC * $CLK_PERIOD}] -clock clk $in_ports
set_output_delay [expr {$IO_FRAC * $CLK_PERIOD}] -clock clk [all_outputs]

# -no_autoungroup keeps module boundaries so per-module area stays reportable.
# Plain compile does not auto-ungroup by default.
switch -- $MODE {
  compile       { compile -map_effort medium }
  compile_ultra { compile_ultra -no_autoungroup }
  default       { puts "DC_FLOW_ERROR: unknown DC_MODE $MODE"; exit 1 }
}

report_area -nosplit                       > $OUT/area.rpt
report_area -hierarchy -nosplit            > $OUT/area_hier.rpt
report_reference -hierarchy -nosplit       > $OUT/reference.rpt
# Top N worst setup paths overall (-nworst N lets several share an endpoint).
report_timing -delay_type max -max_paths $N_PATHS -nworst $N_PATHS -nosplit > $OUT/timing.rpt
report_constraint -all_violators -nosplit  > $OUT/violators.rpt
report_qor -nosplit                        > $OUT/qor.rpt
report_power -nosplit                      > $OUT/power.rpt

change_names -rules verilog -hierarchy
write -format verilog -hierarchy -output $OUT/${TOP}_netlist.v
write_sdc $OUT/${TOP}.sdc

puts "DC_FLOW_DONE"
exit 0

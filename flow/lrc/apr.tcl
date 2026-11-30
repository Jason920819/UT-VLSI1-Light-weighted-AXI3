if {[catch {
# Identical single-corner physical flow for baseline and candidate.
set root $env(AXI3_ROOT)
set out $env(AXI3_OUT)
set synth $env(AXI3_SYNTH)
set libdir /usr/local/packages/FreePDK45/osu_soc/lib/files
setMultiCpuUsage -localCpu 2
set init_mmmc_file $out/mmmc.tcl
set fp [open $init_mmmc_file w]
puts $fp "set libdir {$libdir}"
puts $fp "set synth {$synth}"
puts $fp {create_library_set -name typical_lib -timing [list $libdir/gscl45nm.lib]
create_rc_corner -name rc_typ -T 27
create_delay_corner -name dc_typ -library_set typical_lib -rc_corner rc_typ
create_constraint_mode -name func -sdc_files [list $synth/mapped.sdc]
create_analysis_view -name typical -constraint_mode func -delay_corner dc_typ
set_analysis_view -setup {typical} -hold {typical}
}
close $fp
set init_verilog $synth/mapped.v
set init_top_cell axi_interconnect_top
set init_lef_file [list $libdir/gscl45nm.lef]
set init_pwr_net vdd
set init_gnd_net gnd
init_design
foreach cell {AOI21X1 AOI22X1 DFFSR NAND2X1 NAND3X1 NOR2X1 TBUFX1} {
  setDontUse $cell true
}
setDesignMode -process 45
floorPlan -site CoreSite -r 1.0 0.45 12 12 12 12
globalNetConnect vdd -type pgpin -pin vdd -inst *
globalNetConnect gnd -type pgpin -pin gnd -inst *
globalNetConnect vdd -type tiehi -inst *
globalNetConnect gnd -type tielo -inst *
addRing -nets {vdd gnd} -type core_rings -follow core -layer {top metal5 bottom metal5 left metal6 right metal6} -width 2 -spacing 1 -offset 1
setPinAssignMode -pinEditInBatch true
editPin -pin [dbGet top.terms.name m_*] -side LEFT -layer metal3 -spreadType SIDE
editPin -pin [dbGet top.terms.name s_*] -side RIGHT -layer metal3 -spreadType SIDE
editPin -pin {clk rst_n} -side TOP -layer metal2 -spreadType SIDE
setPinAssignMode -pinEditInBatch false
setPlaceMode -place_global_cong_effort high
place_opt_design
sroute -connect {corePin} -nets {vdd gnd} -allowJogging 1 -allowLayerChange 1
saveDesign $out/placed.enc
set_ccopt_property buffer_cells {CLKBUF1 CLKBUF2 CLKBUF3 BUFX2 BUFX4}
set_ccopt_property inverter_cells {INVX1 INVX2 INVX4}
create_ccopt_clock_tree_spec
set_ccopt_property target_max_trans 0.15
ccopt_design
saveDesign $out/cts.enc
setNanoRouteMode -routeTopRoutingLayer 6
setNanoRouteMode -routeWithTimingDriven true
routeDesign
saveDesign $out/preopt_route.enc
setAnalysisMode -analysisType onChipVariation -cppr both
optDesign -postRoute -setup -hold
optDesign -postRoute -drv
setExtractRCMode -engine postRoute -effortLevel low
extractRC
timeDesign -postRoute -outDir $out/timing_setup -numPaths 20
timeDesign -postRoute -hold -outDir $out/timing_hold -numPaths 20
redirect $out/area.rpt {report_area}
redirect $out/check_timing.rpt {check_timing -verbose}
verifyConnectivity -type all -report $out/connectivity.rpt
verify_drc -report $out/drc.rpt
saveNetlist $out/routed.v
rcOut -spef $out/routed.spef
write_sdf $out/routed.sdf
saveDesign $out/routed.enc
defOut -floorplan -netlist -routing $out/routed.def
puts "AXI3_APR_COMPLETE"

} failure]} {
 puts "AXI3_APR_FAILED: $failure"
 puts $errorInfo
 exit 1
}
exit 0

# Run one checkpoint per Innovus GUI session, optionally under Xvfb.
# AXI3_CHECKPOINT and AXI3_IMAGE_DIR must refer to local permitted artifacts.
if {[catch {
  source $env(AXI3_CHECKPOINT)
  set out $env(AXI3_IMAGE_DIR)
  file mkdir $out
  set fp [open $out/identity.txt w]
  puts $fp "design [dbGet top.name]"
  puts $fp "instances [llength [dbGet top.insts.name]]"
  puts $fp "die_box [dbGet top.fPlan.box]"
  puts $fp "core_box [dbGet top.fPlan.coreBox]"
  close $fp
  deselectAll
  fit
  foreach layer {metal1 metal2 metal3 metal4 metal5 metal6 via1 via2 via3 via4 via5} {
    setLayerPreference $layer -isVisible 1
  }
  redraw
  dumpToGIF $out/core.gif
  foreach layer {metal1 metal2 metal3 via1 via2 via3} {
    setLayerPreference $layer -isVisible 0
  }
  redraw
  dumpToGIF $out/upper_routing.gif
  puts "LAYOUT_EXPORT_PASS"
} message]} {
  puts stderr $message
  exit 1
}
exit

clear -all
check_cov -init
set defs [list +define+FORMAL +define+BUG=$::env(BUG)]
if {[info exists ::env(STARVE)]} { lappend defs +define+STARVE }
analyze -sv12 {*}$defs rtl/pcie_ep.sv formal/pcie_props.sv formal/bind.sv
elaborate -top pcie_ep
clock clk
reset -expression {!rst_n}
set_prove_time_limit 900s
prove -all
report
report -file fpv_bug$::env(BUG).rpt -force
set cex [get_property_list -include {type {assert} status {cex}}]
puts "CEX_COUNT [llength $cex]"
foreach p $cex { puts "CEX $p" }
check_cov -measure
check_cov -report
exit -force

open_project /home/user/pulpissimo/target/fpga/pulpissimo-nexys/pulpissimo-nexys.xpr

reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1

set status [get_property STATUS [get_runs impl_1]]
puts "IMPL_1 STATUS: $status"
if {![string match "*Complete*" $status]} {
    puts "ERROR: impl_1 failed: $status"
    exit 1
}

open_run impl_1
file mkdir reports_hwpe_impl
report_utilization -file reports_hwpe_impl/utilization.rpt
report_utilization -hierarchical -hierarchical_depth 4 -file reports_hwpe_impl/utilization_hier.rpt
report_timing_summary -delay_type min_max -max_paths 10 -file reports_hwpe_impl/timing_summary.rpt
report_route_status -file reports_hwpe_impl/route_status.rpt
report_power -file reports_hwpe_impl/power.rpt
close_project
puts "IMPL_1 + BITSTREAM COMPLETE AND REPORTS WRITTEN TO reports_hwpe_impl/"

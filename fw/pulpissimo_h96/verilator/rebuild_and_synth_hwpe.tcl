set PART "xc7a100tcsg324-1"
set BOARD_PART "digilentinc.com:nexys-a7-100t:1.0"
set HAS_BOARD [expr {[llength [get_board_parts -quiet $BOARD_PART]] > 0}]
set base_dir [pwd]

create_project pulpissimo-nexys . -force -part $PART
if {$HAS_BOARD} { set_property board_part $BOARD_PART [current_project] }

source ../pulpissimo/tcl/add_sources.tcl

set DEFINES "FPGA_TARGET_XILINX=1 PULP_FPGA_EMUL=1 AXI4_XCHECK_OFF=1 NEXYS=1"
set_property verilog_define $DEFINES [current_fileset]

add_files -norecurse rtl/xilinx_pulpissimo.v
read_ip ips/xilinx_clk_mngr/xilinx_clk_mngr.srcs/sources_1/ip/xilinx_clk_mngr/xilinx_clk_mngr.xci
read_ip ips/xilinx_slow_clk_mngr/xilinx_slow_clk_mngr.srcs/sources_1/ip/xilinx_slow_clk_mngr/xilinx_slow_clk_mngr.xci

add_files -norecurse rtl/fpga_clk_gen.sv
add_files -norecurse rtl/fpga_slow_clk_gen.sv
add_files -norecurse rtl/fpga_bootrom.sv
add_files -norecurse rtl/pad_functional_xilinx.sv
add_files -norecurse rtl/pulp_clock_gating_xilinx.sv
add_files -norecurse rtl/cv32e40p_clock_gate_xilinx.sv

set_property top xilinx_pulpissimo [current_fileset]
update_compile_order -fileset sources_1

add_files -fileset constrs_1 -norecurse constraints/nexys4DDR.xdc

set_property STEPS.SYNTH_DESIGN.ARGS.FLATTEN_HIERARCHY none [get_runs synth_1]
set_property -name {STEPS.SYNTH_DESIGN.ARGS.MORE OPTIONS} -value -sfcu -objects [get_runs synth_1]

set pre_opt_tcl [file join $base_dir tcl pre_opt_tieoff.tcl]
set_property STEPS.OPT_DESIGN.TCL.PRE $pre_opt_tcl [get_runs impl_1]
set_property "steps.opt_design.args.directive" "RuntimeOptimized" [get_runs impl_1]
set_property "steps.place_design.args.directive" "RuntimeOptimized" [get_runs impl_1]
set_property "steps.route_design.args.directive" "RuntimeOptimized" [get_runs impl_1]

launch_runs synth_1 -jobs 4
wait_on_run synth_1

set status [get_property STATUS [get_runs synth_1]]
puts "SYNTH_1 STATUS: $status"
if {![string match "*Complete*" $status]} {
    puts "ERROR: synth_1 failed: $status"
    exit 1
}

open_run synth_1
file mkdir reports_hwpe
report_utilization -file reports_hwpe/utilization.rpt
report_utilization -hierarchical -hierarchical_depth 4 -file reports_hwpe/utilization_hier.rpt
report_timing_summary -delay_type min_max -max_paths 10 -file reports_hwpe/timing_summary.rpt
report_power -file reports_hwpe/power.rpt
close_project
puts "SYNTH_1 COMPLETE AND REPORTS WRITTEN TO reports_hwpe/"

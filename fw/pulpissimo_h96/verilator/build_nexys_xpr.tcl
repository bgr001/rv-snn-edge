# Creates the Clocking Wizard IPs (xilinx_clk_mngr, xilinx_slow_clk_mngr) and
# builds a ready-to-open Vivado GUI project: pulpissimo-nexys.xpr (xc7a100tcsg324-1).

set PART "xc7a100tcsg324-1"
set BOARD_PART "digilentinc.com:nexys-a7-100t:1.0"
set HAS_BOARD [expr {[llength [get_board_parts -quiet $BOARD_PART]] > 0}]
puts "Part: $PART | Board part installed: $HAS_BOARD"

set FC_CLK_FREQ_MHZ   10
set PER_CLK_FREQ_MHZ  5
set SLOW_CLK_FREQ_MHZ 8

set base_dir [pwd]

# 1. Create and synthesize xilinx_clk_mngr IP
cd [file join $base_dir ips xilinx_clk_mngr]
create_project xilinx_clk_mngr . -force -part $PART
if {$HAS_BOARD} { set_property board_part $BOARD_PART [current_project] }
create_ip -name clk_wiz -vendor xilinx.com -library ip -module_name xilinx_clk_mngr
set_property -dict [list \
    CONFIG.PRIM_IN_FREQ {100.000} \
    CONFIG.NUM_OUT_CLKS {2} \
    CONFIG.CLKOUT2_USED {true} \
    CONFIG.RESET_TYPE {ACTIVE_LOW} \
    CONFIG.RESET_PORT {resetn} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ $FC_CLK_FREQ_MHZ \
    CONFIG.CLKOUT2_REQUESTED_OUT_FREQ $PER_CLK_FREQ_MHZ \
    CONFIG.CLKIN1_JITTER_PS {50.0} \
] [get_ips xilinx_clk_mngr]
generate_target all [get_ips xilinx_clk_mngr]
create_ip_run [get_ips xilinx_clk_mngr]
launch_runs xilinx_clk_mngr_synth_1 -jobs 2
wait_on_run xilinx_clk_mngr_synth_1
close_project

# 2. Create and synthesize xilinx_slow_clk_mngr IP
cd [file join $base_dir ips xilinx_slow_clk_mngr]
create_project xilinx_slow_clk_mngr . -force -part $PART
if {$HAS_BOARD} { set_property board_part $BOARD_PART [current_project] }
create_ip -name clk_wiz -vendor xilinx.com -library ip -module_name xilinx_slow_clk_mngr
set_property -dict [list \
    CONFIG.PRIM_IN_FREQ {100.000} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ $SLOW_CLK_FREQ_MHZ \
    CONFIG.USE_SAFE_CLOCK_STARTUP {true} \
    CONFIG.USE_LOCKED {false} \
    CONFIG.RESET_TYPE {ACTIVE_LOW} \
    CONFIG.CLKIN1_JITTER_PS {50.0} \
    CONFIG.FEEDBACK_SOURCE {FDBK_AUTO} \
    CONFIG.RESET_PORT {resetn} \
] [get_ips xilinx_slow_clk_mngr]
generate_target all [get_ips xilinx_slow_clk_mngr]
create_ip_run [get_ips xilinx_slow_clk_mngr]
launch_runs xilinx_slow_clk_mngr_synth_1 -jobs 2
wait_on_run xilinx_slow_clk_mngr_synth_1
close_project

# 3. Create top-level pulpissimo-nexys.xpr ready for Vivado GUI
cd $base_dir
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

# Pre-opt_design hook for impl_1 to tie off unused bootsel/hyper/jtag_trst IOBUFs
set pre_opt_tcl [file join $base_dir tcl pre_opt_tieoff.tcl]
set fd [open $pre_opt_tcl w]
puts $fd {remove_cell i_pulpissimo/i_padframe/i_pulpissimo_pads/i_all_pads/i_all_pads_pads/i_pad_bootsel*}
puts $fd {disconnect_net -objects [get_nets i_pulpissimo/i_soc_domain/bootsel_i*]}
puts $fd {connect_net -objects [get_nets i_pulpissimo/i_soc_domain/bootsel_i*] -net i_pulpissimo/<const0>}
puts $fd {remove_cell i_pulpissimo/i_padframe/i_pulpissimo_pads/i_all_pads/i_all_pads_pads/i_pad_hyper*}
puts $fd {disconnect_net -objects [get_nets i_pulpissimo/i_soc_domain/pad_to_hyper_i*]}
puts $fd {connect_net -objects [get_nets i_pulpissimo/i_soc_domain/pad_to_hyper_i*] -net i_pulpissimo/<const0>}
puts $fd {remove_cell i_pulpissimo/i_padframe/i_pulpissimo_pads/i_all_pads/i_all_pads_pads/i_pad_jtag_trst*}
puts $fd {disconnect_net -objects [get_nets i_pulpissimo/i_soc_domain/jtag_trst_ni]}
puts $fd {connect_net -objects [get_nets i_pulpissimo/i_soc_domain/jtag_trst_ni] -net i_pulpissimo/<const1>}
close $fd
set_property STEPS.OPT_DESIGN.TCL.PRE $pre_opt_tcl [get_runs impl_1]
set_property "steps.opt_design.args.directive" "RuntimeOptimized" [get_runs impl_1]
set_property "steps.place_design.args.directive" "RuntimeOptimized" [get_runs impl_1]
set_property "steps.route_design.args.directive" "RuntimeOptimized" [get_runs impl_1]

close_project
puts "CREATED READY-TO-OPEN PROJECT: [file join $base_dir pulpissimo-nexys.xpr]"

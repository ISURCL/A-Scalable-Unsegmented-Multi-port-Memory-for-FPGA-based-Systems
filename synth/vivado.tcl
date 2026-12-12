# Parameterized out-of-context Vivado synthesis script
# Usage:
#   vivado -mode batch -source synth/vivado.tcl -tclargs \
#     <top> <part> <ports> <width> <fragment_depth> <reorder_depth> <fifo_depth> <out_dir>

set top            [expr {$argc > 0 ? [lindex $argv 0] : "omega_multi_port_memory"}]
set part           [expr {$argc > 1 ? [lindex $argv 1] : "xc7a200tfbg676-2"}]
set ports          [expr {$argc > 2 ? [lindex $argv 2] : 4}]
set width          [expr {$argc > 3 ? [lindex $argv 3] : 64}]
set fragment_depth [expr {$argc > 4 ? [lindex $argv 4] : 512}]
set reorder_depth  [expr {$argc > 5 ? [lindex $argv 5] : 64}]
set fifo_depth     [expr {$argc > 6 ? [lindex $argv 6] : 64}]
set out_dir        [expr {$argc > 7 ? [lindex $argv 7] : "./build/vivado"}]

file mkdir $out_dir

read_verilog rtl/simple_ram.v
read_verilog rtl/reorder_queue.v

if {$top eq "omega_multi_port_memory"} {
    read_verilog rtl/basic_switch_ff.v
    read_verilog rtl/omega_network_ff.v
    read_verilog rtl/linked_list_fifo.v
    read_verilog rtl/omega_multi_port_memory.v
} elseif {$top eq "fully_connected_multi_port_memory"} {
    read_verilog rtl/std_fifo.v
    read_verilog rtl/arbiter.v
    read_verilog rtl/cross_bar.v
    read_verilog rtl/fully_connected_multi_port_memory.v
} else {
    error "Unknown top module '$top'. Expected omega_multi_port_memory or fully_connected_multi_port_memory."
}

read_xdc synth/constraints.xdc

synth_design -mode out_of_context -top $top -part $part \
    -generic PORTS=$ports \
    -generic WIDTH=$width \
    -generic FRAGMENT_DEPTH=$fragment_depth \
    -generic REORDER_DEPTH=$reorder_depth \
    -generic FIFO_DEPTH=$fifo_depth

write_checkpoint -force $out_dir/post_synth.dcp
report_timing_summary -file $out_dir/timing_summary.rpt
report_utilization -file $out_dir/utilization.rpt

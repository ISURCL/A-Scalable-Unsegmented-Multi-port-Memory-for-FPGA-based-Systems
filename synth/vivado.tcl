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

read_verilog -sv rtl/simple_ram.sv
read_verilog -sv rtl/reorder_queue.sv

if {$top eq "omega_multi_port_memory"} {
    read_verilog -sv rtl/basic_switch_ff.sv
    read_verilog -sv rtl/omega_network_ff.sv
    read_verilog -sv rtl/linked_list_fifo.sv
    read_verilog -sv rtl/omega_multi_port_memory.sv
} elseif {$top eq "fully_connected_multi_port_memory"} {
    read_verilog -sv rtl/std_fifo.sv
    read_verilog -sv rtl/arbiter.sv
    read_verilog -sv rtl/cross_bar.sv
    read_verilog -sv rtl/fully_connected_multi_port_memory.sv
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

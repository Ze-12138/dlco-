# Bundled line request stays constant until the returning acknowledgement.
# The MIG generated clock is not yet available while parsing this XDC.
# build.tcl applies the LED12 synchronizer constraint after opt_design.
set_max_delay -datapath_only 20 -from [get_cells -hier -filter {NAME =~ *frames/ticket_reg*}] -to [get_cells -hier -filter {NAME =~ *frames/row_reg* || NAME =~ *frames/bank_reg*}]
set_false_path -to [get_pins -hier -filter {NAME =~ *frames/*_sync_reg*0*/D}]

# The payload is stable for three synchronizer stages and held until ack.
set_max_delay -datapath_only 20 -from [get_cells -hier -filter {NAME =~ *frames/cmd_bus_reg*}] -to [get_cells -hier -filter {NAME =~ *frames/cmd_ui_reg*}]
set_max_delay -datapath_only 20 -from [get_cells -hier -filter {NAME =~ *frames/return_ui_reg*}] -to [get_cells -hier -filter {NAME =~ *frames/return_cpu_reg* || NAME =~ *frames/failed_reg*}]

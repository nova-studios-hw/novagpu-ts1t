# Ejecutado por quartus_sta -t ../verification/sta_batch.tcl desde lab/.
# Sólo analiza la base de datos de ajuste existente: no hace síntesis/fitter.
package require ::quartus::project
package require ::quartus::sta
project_open lane
create_timing_netlist
read_sdc
update_timing_netlist
source ../verification/sta_console.tcl
delete_timing_netlist
project_close

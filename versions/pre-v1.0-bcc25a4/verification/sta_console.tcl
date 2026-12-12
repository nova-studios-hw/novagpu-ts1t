# Stage 16: ejecutar DESDE la consola Tcl de Timing Analyzer, con la netlist
# posajuste ya cargada. NO recompila Quartus, NO usa -return_string.
# La carpeta de trabajo esperada es lab/.
file mkdir ../resultados/sta_reparada
report_clocks -file ../resultados/sta_reparada/clocks.txt
report_ucp -file ../resultados/sta_reparada/unconstrained.txt
report_clock_transfers -file ../resultados/sta_reparada/clock_transfers.txt
report_timing -setup -multi_corner -npaths 150 -detail full_path -show_routing -file ../resultados/sta_reparada/setup_150_full_path.txt
report_timing -hold -multi_corner -npaths 50 -detail full_path -file ../resultados/sta_reparada/hold_50.txt
report_timing -recovery -multi_corner -npaths 30 -detail full_path -file ../resultados/sta_reparada/recovery_30.txt
report_timing -removal -multi_corner -npaths 30 -detail full_path -file ../resultados/sta_reparada/removal_30.txt
report_min_pulse_width -nworst 30 -detail full_path -stdout -file ../resultados/sta_reparada/min_pulse_30.txt

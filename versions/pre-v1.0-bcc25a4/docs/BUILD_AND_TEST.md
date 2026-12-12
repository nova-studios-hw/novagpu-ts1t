# Reproducing Beta on Windows / Quartus

## Tools
- Python 3 (standard library used by the active QA), with the clone root as cwd.
- OSS CAD Suite containing `iverilog`, `vvp`, and `yosys`.
- Intel Quartus Prime Lite **24.1std.0**, Cyclone 10 LP device support.
- Optional: compatible remote FPGA Vision CX1/C10 Video lab or owned
  Cyclone 10 LP device `10CL120ZF484I8G`; no real board is bundled.

## Digital QA
In PowerShell, use your own OSS CAD Suite install path:

```powershell
cd C:\path\to\novagpu-ts1t
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
. C:\oss-cad-suite\environment.ps1
python scripts/v10_beta2_qa.py
```

Expect `V10 BETA2 COUNTS: {'PASS': 22, 'FAIL': 0, 'BLOCKED': 0}`
with matching tool behavior. `BLOCKED` on absent simulators is NOT a pass.
The script generates private/oracle output under `build/v10_beta2_qa/`
and temporary `beta2_frame0_mode*.hex` reference vectors. Verify the
build's exact exit status; the printed `QUARTUS: NOT RUN` means it does
not itself perform a Quartus compilation even when the developer separately
completed one.

## Quartus compilation
Open `boards/fpga_vision/lane_v10_beta2.qpf`, set revision
`lane_v10_beta2`, top entity `lane`, device `10CL120ZF484I8G`.
The root contains one active QPF. Keep `beta2_ground_origins.hex` beside
it, because the TTU reads those ground coordinates with `$readmemh`.
Choose Processing > Start Compilation. **Never** weaken the 13.470 ns SDC
to obtain a false timing pass. Check Flow Summary and all timing corners.

In TimeQuest Tcl console (after compiling), use this reliable basic report:

```tcl
create_timing_netlist
read_sdc
update_timing_netlist
report_timing -setup -npaths 20 -file beta2_setup.txt
report_timing -hold -npaths 20 -file beta2_hold.txt
report_ucp -summary -file beta2_unconstrained.txt
check_timing
```

Change the operating condition through the TimeQuest UI and rerun the
reports for every Slow and Fast model supported by this fitted design.
Check recovery, removal and pulse-width summaries in the TimeQuest panel.
Board I/O timing, including `clk_o`, needs real board-specific constraints
rather than assumed ones.

## FPGA demonstration
From the correct revision's `output_files_v10_beta2/` use the locally
generated `lane_v10_beta2.sof` in an authorized FPGA Vision C10 Video
experiment. The FPGA lab supplies the 1280x720 video input clocks/DE/HS/VS.
Check LED/status and different switches, color modes, 3D cube, cast shadow,
fault counter (`E`), render and presentation counters separately.
Never equate output refresh or MP4 file rate with independently measured
unique render fps. Don't upload screenshots containing browser accounts,
saved tabs, addresses or personal desktop details.

## Video capture
The redacted/cropped screen recordings in `media/fpga-vision/` are **not**
direct capture of electrical 60Hz. The lab may show periodically updated
images. A clean observation requires a true continuous video feed or a
hardware framebuffer-ready trace tied to unique frame identifiers.

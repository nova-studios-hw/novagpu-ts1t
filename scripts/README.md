# NovaGPU TS1T 1.0: release and reproduction scripts

- `python scripts/verify_release.py` verifies the shipped SOF, timing evidence, all distributed hashes, and preservation of the original compiled archive. No Quartus installation is needed for this check. It does not execute HDL. Run before editing or rebuilding anything.
- `powershell -ExecutionPolicy Bypass -File scripts/build_quartus.ps1 -Rebuild` runs a new compile in a Quartus-configured shell. If Quartus is not in PATH, add `-QuartusBin 'C:\intelFPGA_lite\24.1std\quartus\bin64'` (adjust to your installation). Work in a separate copy to preserve the released image.
- `powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1` invokes the supplied HDL regression with Icarus Verilog. `bash tests/regression.sh` is the Linux equivalent.
- `bash tests/run_models.sh` runs the supplied independent software checks (Python, NumPy, Pillow, C/C++ toolchain). These are not a substitute for RTL simulation.

The original regression scripts and all test fixtures are distributed in `tests/`. The exact original imported documentation, manifest, historical reference and superseded audit script are retained in `versions/` for provenance. The active audit uses the relocated reference path and the exact compiled QSF hash. Quartus moved the root partition assignment to the end of the QSF; the assignment itself and all RTL/SDC bytes are unchanged.

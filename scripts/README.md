# NovaGPU TS1T 1.0 scripts

These scripts are for the complete compiled 1.0 distribution. They fail closed while the source import is pending.

- `python scripts/verify_release.py`: verify original files, release manifest, exact SOF, timing and reported resources without Quartus.
- `powershell -ExecutionPolicy Bypass -File scripts/build_quartus.ps1 -Rebuild`: optional fresh compile in a Quartus shell; use a separate copy to preserve the distributed programming image.
- `powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1`: run the supplied HDL regression with Icarus Verilog.
- `bash tests/run_models.sh`: independent software/model checks with Python, NumPy, Pillow and C/C++ tools.

The prior scripts are preserved in the complete historical repository snapshot under `versions/`. The full distribution includes all 471 original files, with the original documentation and baseline fixtures archived. The active audit records the exact compiled QSF: Quartus moved the root partition assignment to the end of that file. RTL and SDC are unchanged.

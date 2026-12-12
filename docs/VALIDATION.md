# NovaGPU TS1T 1.0 — validation and timing

The maintainer's supplied project and timing export record Quartus Prime Lite 24.1std.0 Build 1077, device 10CL120ZF484I8G, successful full compilation December 12, 2026, 86,077/119,088 LE, 48,204 registers, 63/278 pins, 2,779,072/3,981,312 memory bits, 360/432 M9K, 212/576 nine-bit multipliers, zero PLLs.

| TimeQuest model | Setup | Hold | Recovery | Removal | Minimum pulse width |
| --- | ---: | ---: | ---: | ---: | ---: |
| Slow 1000 mV 100 C | +0.618 | +0.222 | +7.094 | +3.993 | +6.119 |
| Slow 1000 mV -40 C | +1.387 | +0.358 | +7.494 | +3.756 | +6.075 |
| Fast 1000 mV -40 C | +6.243 | +0.193 | +9.836 | +2.226 | +6.046 |

All values are ns, minimum across applicable clocks. Every reported endpoint TNS is zero; illegal/unconstrained clocks, input/output ports and input/output port paths are zero. Target 13.468 ns, nominal 74.25 MHz. Slow 100 C same-clock Fmax estimate 77.82 MHz, not a validated operating point.

SOF SHA-256: d85790864968dd35fbfa26f8fe0f12d6a8b044923a8d5ef02698d70518572969.

| Evidence | Status |
| --- | --- |
| Full compilation / Fitter / reported timing | PASS, actual supplied Quartus reports |
| Physical C10 normal/CX1 | Recording shows textured cube, red ground, shadow and diagnostic pattern |
| C driver / JPEG / independent CRC oracle | Supplied software PASS: 12,288 bits and byte-identical packet |
| Video model | Supplied software PASS: 52 frames, 47,923,200 pixels, no mismatch |
| Geometry oracle | 58,880 ground pixels, no diagonal gap, 54,524 interior pixels |
| Full final RTL regression | Pending fresh execution record |
| Same-SOF A/B, invalid CRC and ROM motion | Pending separate physical evidence |
| Continuous stability/unique rendered FPS, portable board integration | Not measured |
| OpenGL certification | Not claimed |

Build the supplied project with Quartus device support: open lab/lane.qpf or run quartus_sh --flow compile lane in lab. Review output_files/lane.sta.rpt and lane.sta.summary, lane.fit.rpt, lane.map.rpt and lane.flow.rpt. Check the SOF hash. Run software tests with bash tests/run_models.sh and HDL with bash tests/regression.sh or the PowerShell counterpart; Icarus Verilog is required. The stricter validation script requires fresh HDL logs and captures. For physical follow-up, use C10 normal, program the correct SOF, capture ROM at multiple instants, upload cubo.jpg unmodified, record at least three outputs, compare an alternative scene and an invalid CRC with the same SOF. Save board ID, switch state and capture times.

## Distribution integrity

The supplied archive contains 471 files. The compiled QSF differs from the pre-build QSF only in the position of the root partition assignment and blank lines. The distributed audit recognizes the exact compiled QSF hash. RTL and SDC are unchanged. Once the complete archive is imported, `python scripts/verify_release.py` checks all original bytes and the 24 reported timing checks without recompiling. This check and the structural audit passed locally on the prepared distribution; the full HDL regression remains pending.

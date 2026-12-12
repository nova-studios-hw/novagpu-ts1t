# NovaGPU TS1T 1.0: build and evidence register

## Hardware build and provenance

The maintainer supplied the exact compiled project archive, combined TimeQuest/Fitter report and an original 46.6-second physical test recording. This build used Quartus Prime Lite 24.1std.0 Build 1077, Cyclone 10 LP 10CL120ZF484I8G, top/revision `lane`. Full compilation succeeded on December 12, 2026. The SOF SHA-256 agrees between the supplied archive and the raw timing export:

```
d85790864968dd35fbfa26f8fe0f12d6a8b044923a8d5ef02698d70518572969
```

| Resource | Result |
| --- | ---: |
| Logic elements | 86,077 / 119,088 (72.28%) |
| Registers | 48,204 |
| Pins | 63 / 278 |
| Virtual pins | 0 |
| Logical memory bits | 2,779,072 / 3,981,312 (69.80%) |
| M9Ks | 360 / 432 (83.33%) |
| Embedded multiplier 9-bit elements | 212 / 576 |
| PLL | 0 / 4 |

Clock input and generated output: 13.468 ns, nominal 74.25 MHz. The supplied TimeQuest summary reports the following minimum slack across applicable clocks in each corner (ns). Every reported endpoint TNS is zero.

| Model | Setup | Hold | Recovery | Removal | Min pulse width |
| --- | ---: | ---: | ---: | ---: | ---: |
| Slow 1000 mV 100 C | +0.618 | +0.222 | +7.094 | +3.993 | +6.119 |
| Slow 1000 mV -40 C | +1.387 | +0.358 | +7.494 | +3.756 | +6.075 |
| Fast 1000 mV -40 C | +6.243 | +0.193 | +9.836 | +2.226 | +6.046 |

Illegal/unconstrained clocks, input/output ports and input/output port paths are all reported as zero. This is timing closure for the supplied constraints and fitted image, not an electrical compliance certification. Worst setup is in perspective attribute interpolation (`triangle[406]` to `pi2[52]`). Fmax for same-clock paths is 77.82 MHz at slow 100 C; it is not a guarantee of valid operation at that frequency. No operating clock increase is claimed. The exact board SDC is preserved. The supplied compiled QSF differs from the pre-build QSF only by the position of the root partition assignment and blank lines. The active structural audit records the compiled QSF hash; the original audit and baseline manifest remain archived.

Evidence: `lab/output_files/lane.sta.summary`, `lane.sta.rpt`, `lane.fit.rpt`, `lane.map.rpt`, `lane.flow.rpt`, `NOVAGPU_1.0_TIMING.txt`. The `.sof` is in `lab/output_files/`. Do not program the archived historical image. Check its SHA-256 after download and use a fresh Quartus build if modifying RTL. The entire compiled database is provided for provenance; it is tool-version-dependent, not required for a clean synthesis.

## What has and has not been demonstrated

| Check | Status / evidence |
| --- | --- |
| Quartus full compile and Fitter | PASS, maintainer's raw reports |
| Timing at target period | PASS, all reported timing corners and TNS |
| Physical C10 normal/CX1 video | Demonstrated in original recording: textured cube, red ground, shadow and diagnostic pattern |
| Driver C and JPEG packet | PASS in supplied software logs: exact 12,288 bits and reference packet regeneration |
| Output model | PASS in supplied C++ log: 52 frames, 47,923,200 pixel comparisons, no mismatch |
| Geometry oracle | PASS for independent geometry model: 58,880 ground pixels, zero diagonal gap, A/B distinct labels |
| Full RTL simulation of final sources | No new execution record supplied; pending |
| Same-SOF physical scene A/B, invalid CRC | Pending separate evidence |
| ROM motion with fixed framing | Pending dedicated recorded check |
| Continuous frame-by-frame stability / 60 newly rendered frames/s | Not measured by remote snapshot video or HUD |
| Portable AXI/VGA top physical operation | Not demonstrated by this board test |
| OpenGL conformance, generalized game support | Not claimed |

The supplied software model tests missing input lines, interruption, inverted input sync, four reset offsets, two-bank alternation and input CRC. A PASS does not imply the Verilog or fitted hardware has been exhaustively verified. The accompanying rendered-looking diagnostic PNGs are model/oracle outputs, not board captures. Real board evidence is under `media/`.

## Reproduction and regression

From the repository root, install Python 3 with NumPy and Pillow, a C compiler and C++17 compiler, then run `bash tests/run_models.sh` (Linux/WSL). With Icarus Verilog installed, run `bash tests/regression.sh` or `powershell -ExecutionPolicy Bypass -File tests/regression.ps1`. The testbenches check CRC and scene bank ownership, token matching, GIA, filter coverage, the portable video/MMIO path, full ROM and external-scene rendering, independent pin reconstruction, resets, repeated JPEG and bank changes. Outputs go to `resultados/` and `resultados/diagnostico_hdl/`. Keep historical reference fixtures for comparison; logs from earlier builds cannot qualify the current image.

For Quartus, open `lab/lane.qpf`, or in a Quartus shell `cd lab; quartus_sh --flow compile lane; quartus_sta lane -c lane`. In PowerShell, `Get-FileHash .\output_files\lane.sof -Algorithm SHA256`. Recheck resource use, all timing corners and constraints after any source change. The `tests/validar_entrega.py` script remains a stricter digital gate: it requires fresh HDL PASS logs and captures in addition to the synthesis results and explicit acceptance of changed metrics. A cloned repository may have equalized file timestamps; rebuild for that gate. Do not mark that gate PASS on the basis of the current video alone.

## Physical follow-up

1. Program only the current SOF in C10 normal/CX1; all three switches OFF. Capture ROM at different instants; pose should change while bars and framing stay fixed.
2. Submit `driver/cubo.jpg` unchanged. Refresh and save at least three output captures; compare spatial placement excluding HUD. The host pose should be fixed.
3. Without reprogramming, submit `resultados/escena_b.jpg`; verify a distinct scene. Then submit `resultados/escena_crc_invalido.jpg`; the active scene should remain unchanged. This is a negative test only.
4. Toggle SW0 for the independent pattern. Save capture timestamps, board identifier, input filename, SOF hash and observations. If only the GPU path fails, isolate render/framebuffer; if both fail, check physical clock/capture.

The release records a physically demonstrated experimental GPU and successful timing. These remaining verification tasks are openly documented, not treated as completed tests.

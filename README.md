# NovaGPU TS1T 1.0

**A source-available experimental graphics processor, implemented in Verilog and demonstrated on a physical Cyclone 10 LP FPGA.**

NovaStudios presents a complete small-scale graphics architecture: host-submitted triangle scenes, FP32 geometry, tiled depth-tested rasterization, texture sampling, specialized directional shadow visibility, and independent video presentation. NovaGL is a C user-space graphics API implementing selected OpenGL 1.1-style fixed-function calls.

![Physical FPGA output recorded in the C10 laboratory](media/fpga-hardware-test.png)

[Watch the original physical FPGA recording (MP4)](media/fpga-hardware-test.mp4) | [Release notes](RELEASE_NOTES.md) | [Hardware validation](docs/VALIDATION.md)

## Hardware evidence

| Property | Measured or configured result |
|---|---:|
| FPGA | Cyclone 10 LP 10CL120ZF484I8G |
| Quartus Prime Lite | 24.1std.0 Build 1077 |
| Full compilation | Successful, Dec 12, 2026 |
| Target pixel clock | 74.25 MHz (13.468 ns) |
| Logic elements | 86,077 / 119,088 (72.28%) |
| Registers | 48,204 |
| Block memory bits | 2,779,072 / 3,981,312 (69.80%) |
| M9K blocks | 360 / 432 (83.33%) |
| 9-bit multipliers | 212 / 576 (36.81%) |
| Worst setup slack | +0.618 ns |
| Worst hold slack | +0.193 ns |
| Design-wide TNS | 0 for all reported check types |
| Fmax, slow 100 C model | 77.82 MHz (input-clock same-clock estimate) |
| Internal framebuffer | 640 x 480, two 4-bit indexed surfaces |
| Physical video | 1280 x 720p60 nominal scanout, 4:3 image with side bars |

The maintainer's recording shows a checker-textured cube, a continuous red ground surface, a visible shadow, and the independent diagnostic pattern on the C10 normal CX1 laboratory. This demonstrates physical FPGA operation; it is not proof of sustained 60 unique rendered frames/s, full OpenGL compatibility, or exhaustive visual stability. The complete Quartus reports and the exact programming image are included. The timing report and SOF hash identify the supplied build; a reproducible build from the repository requires the same tool and device settings.

## Architecture

```mermaid
flowchart TD
  A[Application C / NovaGL] --> B[NGP1 scene packet / JPEG transport]
  B --> C[Scene link: CRC and bank commit]
  C --> D[NEON FP32 / MVP / clipping / projection]
  C --> E[TTU / BVH directional shadow visibility]
  E --> F[GIA / AFA / MPE / NEXUS / MVU / shadow filter]
  D --> G[Tile binner / UV / texture sampling / depth]
  F --> G
  C --> H[Token matching / material shader]
  H --> D
  G --> I[NEON SIMD color / PVA]
  I --> J[Back framebuffer / drained writes]
  J --> K[Front framebuffer / vertical blank swap]
  K --> L[Autonomous 720p scanout / palette / HUD]
```

The two hardware targets are distinct: `lab/lane.v` is the physically tested board integration; `rtl/novagpu.v` is a portable AXI4-Lite/memory/video top that requires a separate board integration and validation.

## Getting started

1. Download the release or clone the repository. Use Quartus Prime Lite 24.1 with Cyclone 10 LP device support. Open `lab/lane.qpf` (top `lane`). The included `lab/output_files/lane.sof` is the maintainer's compiled image for this exact FPGA, not a generic bitstream.
2. In C10 normal (CX1), program the SOF and leave all three switches off. With ordinary input, the startup ROM scene is designed to rotate. Upload `driver/cubo.jpg` as JPEG input to submit a fixed 24-degree scene. Keep the file unchanged; it encodes commands, not a photograph of the output. Refresh the output capture.
3. Try `resultados/escena_b.jpg` without changing the SOF; the expected geometry and material differ. Try `resultados/escena_crc_invalido.jpg` only as a negative test after establishing a valid active scene. It should leave the active scene unchanged. These A/B and negative hardware tests are not yet recorded in the supplied evidence.
4. Turn `enable_in(0)` on to request the independent video diagnostic pattern; turn it off to return to rendering. This diagnostic does not replace the graphics pipeline.
5. For a fresh build, use **Processing > Start Compilation** in Quartus or run `quartus_sh --flow compile lane` from `lab/` in a Quartus-configured shell. Preserve the board SDC and verify all TimeQuest corners after any source or toolchain change.

The programming image SHA-256 is `d85790864968dd35fbfa26f8fe0f12d6a8b044923a8d5ef02698d70518572969`, matching the maintainer's timing export. Use `Get-FileHash lab/output_files/lane.sof -Algorithm SHA256` in PowerShell or `sha256sum lab/output_files/lane.sof` in Linux. Run `python scripts/verify_release.py` to verify the shipped distribution and timing evidence without Quartus.

## Documentation and repository map

| Location | Contents |
|---|---|
| [Architecture](docs/ARCHITECTURE.md) | Active and portable pipelines, named technologies, full RTL inventory, memory, MMIO |
| [NovaGL driver](docs/DRIVER.md) | API semantics, application build, texture limits, NGP1 bit layout and CRC |
| [Video subsystem](docs/VIDEO.md) | Independent timing, bank ownership, input recovery, shadow stability, pixel alignment |
| [Verification](docs/VALIDATION.md) | Evidence matrix, three timing corners, build and simulation instructions, open tests |
| `rtl/` | All 37 RTL files |
| `lab/` | Board project, pin assignments, timing constraints, ROM data, generated Quartus databases and reports |
| `driver/` | C library, public header, example, image transport tools, sample JPEG |
| `scripts/` | Release-integrity verifier, optional rebuild and HDL regression entry points |
| `tests/` | Unit and integration testbenches, reference oracles, regression scripts and fixtures |
| `resultados/` | Executed software/model logs, diagnostic images and alternative scene packages |
| `versions/build-reference/` | Historical validation inputs retained for test reproducibility; do not program its old SOF |
| `media/` | Physical FPGA recording and a frame extracted from that recording |
| `versions/` | Earlier repository and original documentation preserved as historical material |
| [Raw timing export](NOVAGPU_1.0_TIMING.txt) | Original combined STA/Fitter report and SOF hash |

## Scope and limitations

NovaGL implements a bounded subset of OpenGL 1.1-style calls through its own C API. It is not Khronos-conformant, not a drop-in OpenGL implementation, not a system graphics driver, and not a PCIe card. The current hardware supports bounded triangle lists, one 16 x 16 texture per scene, limited materials and a 4-bit output palette. Directional shadow visibility is specialized; general-purpose ray tracing, reflections, global illumination and arbitrary shader programs are not demonstrated. NEON is a project-local name, unrelated to Arm NEON. The 128 SIMD lanes perform integer color operations rather than 128 independent FP32 shader cores.

The 1.0 release records a successful build and physical demonstration. The full HDL regression, two-scene physical comparison, CRC rejection and quantitative frame stability remain follow-up validation work; see the verification document.

## License and attribution

See `LICENSE` and the applicable source-file notices. The existing source-available evaluation/study license is preserved, not replaced with an OSI-approved open-source license. Its existing scope wording should be reviewed by the maintainer for this distribution. Historical grants and third-party notices remain intact. The board pinout/SDC retain the FPGA Vision Remote Lab / Hochschule Bonn-Rhein-Sieg notices. The Quartus artifacts retain their Altera tool notices. No endorsement by Arm, Khronos, Altera or the laboratory is implied.

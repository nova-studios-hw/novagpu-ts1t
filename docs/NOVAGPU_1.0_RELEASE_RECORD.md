# NovaGPU TS1T 1.0 — hardware release record

**Publication status:** The maintainer supplied a compiled project archive, raw timing reports and a recording of the physical FPGA test. This record describes that build; the full source and binary import and GitHub Release publication are separate operations.

NovaGPU TS1T is a source-available experimental graphics processor developed by NovaStudiós. Its Cyclone 10 LP implementation combines a fixed-function geometry and tile rasterization pipeline, texture sampling, depth testing, specialized directional shadow visibility and an autonomous video output controller. NovaGL is a custom C user-space graphics API implementing selected OpenGL 1.1-style calls, not a certified OpenGL implementation or drop-in system driver.

## Verified build

| Item | Result |
| --- | --- |
| FPGA | 10CL120ZF484I8G |
| Quartus | Prime Lite 24.1std.0 Build 1077 |
| Fitter | Successful, December 12, 2026 |
| Target clock | 74.25 MHz (13.468 ns) |
| Logic elements | 86,077 / 119,088 |
| Registers | 48,204 |
| RAM | 2,779,072 / 3,981,312 bits; 360 / 432 M9K |
| 9-bit multipliers | 212 / 576 |
| Worst setup / hold | +0.618 / +0.193 ns |
| Recovery / removal | +7.094 / +2.226 ns |
| Minimum pulse width | +6.046 ns |
| Design-wide TNS | 0 for all reported check types |
| Unconstrained clocks and I/O paths | 0 in the report |
| Input-clock Fmax at slow 100 C | 77.82 MHz |

SOF SHA-256: `d85790864968dd35fbfa26f8fe0f12d6a8b044923a8d5ef02698d70518572969`. This matches the maintainer's exported report.

## Hardware evidence and scope

A 46.6-second recording of the C10 normal remote FPGA laboratory (CX1) shows a checker-textured cube, a continuous red ground plane, a visible shadow and the independent video diagnostic pattern. Repeated output snapshots are consistent with a stable view. This is evidence of operation on physical FPGA hardware, not a continuous frame-by-frame capture or independent proof of 60 newly rendered frames per second. ROM rotation, A/B external-scene selection and rejection of a malformed CRC still need separate recorded checks. Full HDL regression is not claimed.

The hardware uses a 640 × 480 internal indexed framebuffer and nominal 1280 × 720p60 scanout. The pixel-clock cadence is not a benchmark of arbitrary rendering workloads. The portable AXI/VGA top is a distinct target and is not the subject of this physical result.

The previous repository tree has been preserved intact in [versions/pre-v1.0-bcc25a4](../versions/pre-v1.0-bcc25a4). Its historical licenses and notices remain intact. No commercial performance, OpenGL conformance or general-purpose ray tracing claim is made.

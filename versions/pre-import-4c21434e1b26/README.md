# NovaGPU TS1T 1.0 — hardware release preparation

**Source-available experimental graphics processor in Verilog, demonstrated on a physical Cyclone 10 LP FPGA.**

The supplied 1.0 project has successfully compiled and demonstrated graphics on C10 normal/CX1. Its architecture includes FP32 geometry, tile rasterization, texturing, specialized directional shadow visibility and autonomous 720p video. NovaGL implements selected OpenGL 1.1-style fixed-function calls through its own C API; no OpenGL conformance or general game compatibility is claimed.

| Hardware result | Value |
| --- | --- |
| FPGA | 10CL120ZF484I8G |
| Target clock | 74.25 MHz |
| Logic | 86,077 / 119,088 |
| RAM | 2,779,072 bits; 360 / 432 M9K |
| Worst setup / hold | +0.618 / +0.193 ns |
| TNS | Zero in all reported checks |

[Architecture](docs/ARCHITECTURE.md) · [NovaGL driver](docs/DRIVER.md) · [Video](docs/VIDEO.md) · [Validation](docs/VALIDATION.md)

**Repository import status:** this documentation describes the supplied 1.0 build. The complete compiled archive, current RTL, SOF, video and timing-file import and tagged release are not yet published. Existing root source files remain the previous snapshot until the atomic import is completed. Do not treat them as the demonstrated 1.0 image.

The previous repository snapshot, including all prior documentation and its historical notices, is preserved in [versions/pre-v1.0-bcc25a4](versions/pre-v1.0-bcc25a4). The existing evaluation/study license remains unchanged.

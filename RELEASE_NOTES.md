# NovaGPU TS1T 1.0 | Physical FPGA milestone

NovaStudios presents the first public 1.0 hardware milestone for NovaGPU TS1T: a source-available experimental graphics processor in Verilog, demonstrated on the Cyclone 10 LP 10CL120ZF484I8G. The package combines the RTL, NovaGL C driver, sample command JPEGs, the exact compiled SOF, raw build/timing evidence, test infrastructure and the original physical test recording.

Highlights:

- FP32 geometry, homogeneous clipping, tile rasterization with depth testing and perspective texture coordinates.
- NEON SIMD128 integer color lanes, token matching, specialized TTU/BVH directional shadows, GIA scheduling, AFA/MVU sampling, MPE/NEXUS coordinate reads, PVA color conversion and indexed framebuffer.
- Independent nominal 720p60 scanout at 74.25 MHz, two 640 x 480 indexed color surfaces and blanking-boundary publication.
- NovaGL implements selected OpenGL 1.1-style fixed-function calls through a custom C API and NGP1 scene transport. Not a certified OpenGL implementation or a system graphics driver.
- Quartus Prime Lite 24.1 successful full compilation. 86,077 LE (72.28%), 2,779,072 memory bits, 360 M9K, 212 9-bit multipliers. Worst setup +0.618 ns; hold +0.193 ns; zero endpoint TNS in all reported checks, zero reported unconstrained clocks and I/O paths.
- Original physical recording: checker-textured cube, red ground plane, directional shadow and independent diagnostic pattern.

Programming image SHA-256: `d85790864968dd35fbfa26f8fe0f12d6a8b044923a8d5ef02698d70518572969`.

Read the architecture, driver, video and validation documents before reproducing the experiment. The release records physical FPGA operation and the supplied timing closure; full final RTL regression, same-SOF A/B and CRC-negative hardware validation, continuous frame-by-frame measurements and full OpenGL compatibility are not claimed.

Historical files are retained under `versions/`. Existing licensing notices are preserved. No commercial performance, general-purpose ray tracing or arbitrary game compatibility claim is made.

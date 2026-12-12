# NovaGPU TS1T 1.0 — architecture reference

This describes the maintainer's compiled 1.0 build, whose complete source import is pending on the default branch. See the validation register for evidence and limits.

The physical top is `lab/lane.v`, operating on the Cyclone 10 LP 10CL120ZF484I8G at 74.25 MHz. A C application calls NovaGL, encodes NGP1 geometry/texture records as a JPEG and sends them through the laboratory video input. The receiver validates CRC and publishes the scene bank at a render boundary. A geometry pipeline performs FP32 matrix transformation, homogeneous clipping and viewport projection. A tile binner dispatches triangles to 16 x 16 tiles; rasterization resolves edge coverage, perspective UV and LESS depth, RGB565 texture modulation, shadow visibility and color. The writer stores the final palette indices in the back framebuffer. Presentation reads the front framebuffer, swaps during vertical blanking and outputs RGB/DE/HS/VS using independent 720p timing.

| Technology | Implemented role and scope |
| --- | --- |
| NEON FP32 | `neon_fp32_v076` and `nova_v1_fp32_mvp3`: shared sequential binary32 add/multiply and matrix/vertex processing. Not 128 FP32 ALUs, not Arm NEON. |
| NEON SIMD128 | 128 parallel RGB565 integer color-bias lanes. Not 128 general-purpose shaders. |
| TMU | `token_matching_unit` matches tagged geometry/material tokens with bounded slots and backpressure. Actual texture sampling is in raster/UV logic. |
| TTU / BVH | Specialized directional shadow-caster edge tests and grouped conservative bounds; up to 12 casters in physical scene. No general reflection or global illumination claim. Portable compact intersection module is distinct. |
| GIA | Geometry prediction with confidence; schedules shadow-grid halves, not a neural graphics predictor. |
| AFA | Sampling phase/waveform offsets; fixed phase for external scenes, animated ROM sampling. |
| MVU | Visibility-block interpolation; not full-frame frame generation. |
| MPE | Coordinate prefetch and ready/valid transactions. |
| NEXUS | Small cache on the coordinate lookup path; not a coherent general VRAM hierarchy. |
| Budget controller | Windowed admission of visibility work, not a guarantee of arbitrary frame rate. |
| Shadow filter | Bilinear reconstruction and 4 x 4 ordered threshold pattern. |
| Shader cluster | Bounded material/color operations, not GLSL or arbitrary shader programming. |
| Raster/Z | Homogeneous clipping, perspective UV/depth interpolation, 16 x 16 tiles, depth test and per-material shadow flags. |
| PVA | RGB565 gamma LUT and color conversion before palette reduction. |
| Framebuffer and scanout | Two 640 x 480 four-bit surfaces, drained writer, independent output raster and diagnostic mode. |

The two surfaces consume 2,457,600 logical bits; the fitted build uses 2,779,072 memory bits and 360 M9Ks. The framebuffer uses 300 M9Ks. Per-tile depth avoids a full-screen depth buffer. Output is a 960 x 720 centered image with 160-pixel side bars in 1280 x 720 active video.

The portable `rtl/novagpu.v` target provides AXI4-Lite/MMIO, external-memory arbitration and VGA/video streams with separate pixel clock. Its FIFO/CDC, scanout stream, timing and port multiplexer are not the same as the physically demonstrated board top. It requires its own board, clock, memory and validation; no PCIe or operating-system graphics stack is demonstrated.

The bounded profile supports one 16 x 16 texture and up to 14 triangles per input scene. Complete filenames, pin assignments and source notices are retained in the compiled project distribution. Presence of a module in a project does not prove it survives synthesis or is exercised in every scene.

# NovaGPU TS1T 1.0 — architecture and RTL reference

## Physical target and datapath

The physical design is `lab/lane.v` on 10CL120ZF484I8G. It receives a 74.25 MHz pixel clock and forwards it as `clk_o`. The SDC period is 13.468 ns. This is a parallel RGB/DE/HS/VS board interface, not an integrated HDMI/DisplayPort PHY or PCIe endpoint. The internal 640 x 480 framebuffer is scaled to a 960 x 720 region in a 1280 x 720 active picture with 160-pixel side bars. There are 1,237,500 pixel clocks per nominal 60 Hz frame. Rendering a new image every refresh is workload-dependent.

```text
C application -> NovaGL -> NGP1 scene records -> JPEG -> input RGB
 -> nova_scene_link (CRC, double-banked scene, commit at POSE)
    | projection, FP32 XYZ, material, UV, texture
    | quantized shadow-caster geometry
    +-> directional TTU/BVH <- GIA, AFA, budget, MPE/NEXUS/coordinate ROM
    |       -> 64 x 16 visibility -> MVU -> 512 x 64 shadow filter
    +-> token matching / material shader -> NEON FP32 MVP
        -> homogeneous clipping -> viewport projection -> 40 x 30 tile binning
        -> perspective UV/Z + RGB565 texture + shadow modulation -> tile color/Z
        -> NEON SIMD color -> PVA -> registered 4-bit writer -> back RAM
        -> drained writes + vertical blank publication -> front RAM
        -> autonomous scanout -> palette/HUD -> RGB, DE, HS, VS and clock
```

The startup ROM contains 256 poses (`pose.hex`, `faces.vh`, `indices.vh`); `coordinates.hex` supplies 1,024 shadow sample coordinates. A successfully received host scene becomes active between rendered frames, replacing the startup scene until reset. The front framebuffer remains unchanged while the next image is rendered. A repeated host packet must not mutate the in-flight scene. Input interruption does not disable the output as long as the physical clock continues.

## Named technologies: implementation, role and scope

| Technology | Active implementation | Limits and interpretation |
|---|---|---|
| NEON FP32 | `neon_fp32_v076`, `nova_v1_fp32_mvp3`: sequential binary32 add/multiply, round-to-nearest/even, matrix multiply for three vertices (84 operations per triangle: 3 x 4 x (4 MUL + 3 ADD)). | Shared arithmetic, not 128 FP32 ALUs or FMA; full IEEE-754 conformance/flags not certified. Project-local name, unrelated to Arm NEON. |
| NEON SIMD128 | `nova_v1_neon_simd128`: 128 parallel combinational RGB565 saturating color-bias paths, processing half a 16 x 16 tile per operation. | Integer color processing, not CUDA-like FP32 cores; subsequent pixel export is sequential. |
| TMU | `token_matching_unit`: associates face/material tokens by tag; eight slots in `lane`, timeout and backpressure. | Here TMU is Token Matching Unit; actual texture sampling is performed by UV/raster logic. |
| Shader cluster | `shader_cluster`, `regfile`, `warp_scheduler`, `exec_unit`: material operation 6 averages R/G channels; `lane` supplies the same color operand and preserves blue. | No application-programmable GLSL/shader ISA claim; MVP uses the FP32 path. |
| TTU | `nova_shadow_visibility`: directional projected triangle edge tests, early exit on first blocker, up to 12 caster triangles; light direction calibrated to (1,3,-1). | Specialized visibility, not general ray tracing, reflections or global illumination. |
| BVH | `cube_shadow_bvh`: two groups of conservative projected bounds reject rays outside the ranges; registered loading. | Small specialized hierarchy, not a general SAH builder. |
| GIA | `gia_predictor`: constant-velocity prediction and error-based confidence, selects which half of the sampling grid is processed first. | Changes scheduling order, not geometry or sample count. |
| AFA | `afa`: waveform LUT, phase and sample offset; host uses a fixed phase/sample index at HOST_MATRIX, ROM retains animated sampling. | Stabilizes host sample phase; shadow equivalence still needs HDL checks. |
| MPE | `nova_v1_mpe_prefetch`: stride-based anticipation of coordinate reads. | Not a complete VRAM controller. |
| NEXUS | `nexus_cache`: 16-line ready/valid read cache on MPE-to-ROM path. | Not a coherent global multi-client cache. |
| MVU | `mvu_interpolate`: combines consecutive 8 x 8 visibility blocks for ROM; current mask used for both host inputs. | Not full-frame motion interpolation or frame generation. |
| Budget controller | `budget_controller`: 128-clock window with RT_PERCENT=90 limits ray admission. | Does not guarantee frame rate for arbitrary scenes. |
| Shadow filter | `nova_shadow_filter`, `nova_alpha_ram`: replicated memories implement four read ports; bilinear reconstruction from 1,024 samples, ordered 4 x 4 threshold over 512 x 64 decisions. | Fine ordered dithering is intentional; it is not an explanation for large scanout bands. |
| Raster/Z | Homogeneous clipping, projection, 16 x 16 tile binning, edge coverage, perspective UV, LESS depth, RGB565 modulation, per-material shadow flags. DRAIN precedes triangle transitions/export. | Up to 14 input triangles, 24 after clipping in `lane`, one 16 x 16 texture per scene. |
| PVA | `pva_color_v05`: RGB565 integer-square gamma LUT, after SIMD color and before palette reduction. | Limited output color precision; some distinct texels quantize to the same index. |
| Presentation | Registered writer, front/back memory, drain before publication, synchronous scanout, palette and HUD. | Physical pixel clock must remain available; the HUD is not a full rendering benchmark. |

## Complete RTL inventory

Names below are existing source filenames and module names, retained to make the build reproducible. The physical and portable integrations have different top-level interfaces.

| File | Responsibility / target |
|---|---|
| `afa.v` | Sampling waveform LUT and phase; physical. |
| `budget_controller.v` | Windowed ray admission; physical. |
| `cube_shadow_bvh.v` | Projected bounding groups; physical. |
| `gia_predictor.v` | Prediction history/confidence; physical. |
| `mvu_interpolate.v` | Block motion/visibility blend; physical. |
| `neon_fp32_v076.v` | Sequential binary32 arithmetic; both. |
| `nexus_cache.v` | Ready/valid coordinate-read cache; physical. |
| `nova_scene_link.v` | NGP1 receiver, CRC, double-banked records; physical. |
| `nova_shadow_filter.v` | Visibility interpolation and ordered dithering; physical. |
| `nova_shadow_visibility.v` | Directional shadow-caster intersection; physical. |
| `nova_v1_async_pixel_fifo.v` | Asynchronous GPU/pixel stream FIFO; portable. |
| `nova_v1_axilite_to_mmio.v` | AXI4-Lite bridge to 32-bit MMIO; portable. |
| `nova_v1_fp32_mvp3.v` | Matrix multiply for three vertices; both. |
| `nova_v1_gray_counter_cdc.v` | Gray-coded diagnostic counter crossing; portable. |
| `nova_v1_host_control.v` | MMIO staging, commands, status, IRQ; portable. |
| `nova_v1_mem_fabric3.v` | Three-client external-memory arbitration; portable. |
| `nova_v1_mpe_prefetch.v` | Prefetch requests; physical and portable reading paths. |
| `nova_v1_neon_simd128.v` | 128 RGB565 color lanes; both. |
| `nova_v1_scanout_stream.v` | Framebuffer stream from external memory; portable. |
| `nova_v1_stage10_recip_pipe.v` | Pipelined attribute reciprocal; both. |
| `nova_v1_stage10_scan_scaler.v` | Elastic line scaler, horizontal 2x and vertical 3/2; portable, distinct from the board's 4:3 scaling. |
| `nova_v1_stage10_uv_pipe.v` | Coverage, perspective UV and depth interpolation; both. |
| `nova_v1_stage8_binner.v` | Triangle storage, tile-overlap dispatch; both. |
| `nova_v1_stage8_fb_writer.v` | Ready/valid external framebuffer writing; portable. |
| `nova_v1_stage8_hclip.v` | Homogeneous clipping and triangulation; both. |
| `nova_v1_stage8_project.v` | Viewport projection and triangle data; both. |
| `nova_v1_stage8_render_core.v` | Shared render controller; both. |
| `nova_v1_stage8_uv_tile.v` | Tile-local color/Z, texture, SIMD, DRAIN and export; both. |
| `nova_v1_stage9_divider.v` | Sequential integer division; both. |
| `nova_v1_ttu_scene_compact.v` | Compact general triangle intersection and serial multiplication; portable, distinct from physical TTU. |
| `nova_v1_video_axis.v` | RGB/sideband stream packing; portable. |
| `nova_v1_video_port_mux.v` | Output stream routing; portable. |
| `nova_v1_video_timing.v` | VGA/720p cadence and underflow/mismatch checks; portable. |
| `novagpu.v` | Portable AXI-Lite/memory/VGA/stream top. |
| `pva_color_v05.v` | RGB565 gamma LUT; physical. |
| `shader_cluster.v` | Register file, scheduler and material execution; physical. |
| `token_matching_unit.v` | Token matching; physical. |
| `lab/lane.v` | Board top, scene/shadow orchestration, framebuffer writer and scanout. |

This inventory describes files and instantiated roles. The presence of a module does not prove it survives optimization in a given top or was separately exercised on the board.

## Memory and framebuffer

The two indexed color surfaces occupy 2 x 307,200 x 4 = 2,457,600 logical bits. The complete fitted design uses 2,779,072 bits and 360 of 432 M9K blocks. Tile-local 16-bit depth is resolved before export, avoiding two full-screen depth buffers. The inferred simple dual-port RAM has 614,400 x 4 entries and a synchronous read; it is not reset by a full array clear.

The writer pipelines `we0/we1/we2`, the tile row offset, pixel column, and back-bank base. Writes use `pixels[address2]` only when `we2` is asserted. The renderer waits for DRAIN and the final write pipeline to empty. The front-bank address is `front*307200 + row_base + col`, where `col=floor(2*(x-160)/3)` and `row_base=640*floor(2*y/3)` inside the active region. The maximum source address is 614,399. The physical pipeline samples address/control, registers the RAM data and then RGB/DE/HS/VS with palette and HUD aligned.

Palette index 0 is black; index 1 is RGB (46,85,95); indices 2–15 expand two red bits, one green bit and one blue bit. Index 1 is reserved to avoid confusing non-clear dark objects with the clear color. A larger palette would consume additional block RAM and require renewed synthesis and timing validation.

## Portable top and MMIO

`novagpu` exposes separate `clk` and `pix_clk`, AXI4-Lite, external-memory request/response, RGB/VGA and logical video streams. `OUTPUT_720P=0` selects 640 x 480 VGA with a 25.175 MHz pixel clock; 1 selects 720p at 74.25 MHz. External memory, a bus/PCIe bridge, board clocking and a physical video transmitter must be supplied by the integration. NovaGL's JPEG transport does not implement this bus driver. The separate portable testbenches do not prove board operation.

| Byte address | 32-bit MMIO meaning |
|---|---|
| 0x000 / 0x004 | ID NVG1 / version 0x00010000 |
| 0x008 / 0x00C | Status / command |
| 0x010 / 0x014 / 0x018 | Submitted/accepted counters / IRQ flags and clear |
| 0x040 / 0x044 / 0x048 | Output/MPE options, NEON/cull/shadow options, U/V/RGB565 texel |
| 0x050–0x060 | TTU result |
| 0x070–0x080 | Frames/fragments/writes/MPE/underflow diagnostics |
| 0x100–0x17C | Matrix/XYZ/UV/color staging |
| 0x200–0x220 | Ray staging |

Commands: 0 BEGIN, 1 TRIANGLE, 2 END, 3 SCAN, 4 TEXEL, 5 RT_CLEAR, 6 RT_LOAD, 7 RT_RAY. `nova_v1_host_control.v` is the authoritative bit-level register map. DMA is not implemented here.

> ARCHIVO HISTÓRICO BETA 2 (9 DE DICIEMBRE DE 2026). Este texto refleja la revisión anterior. Para el avance de NovaGPU TS1T 1.0, la evidencia de la etapa 16 y el plan acotado de la etapa 17, consulte [dossier técnico](NOVAGPU_1_0_DOSSIER_TECNICO.md).

# Beta architecture and engineering path

This document describes the active, electrically fitted Beta design;
it does not claim that every historic conceptual unit is part of its live path.

## Rendering pipeline
The 3D source stores a cube (8 vertices, 12 triangles); the vertex projector
rotates vertices in fixed-point arithmetic, applies perspective projection,
and feeds the triangle edge rasterizer. A 9-bit inverse-depth buffer
determines surface visibility. A 16-bit RGB565 color RAM retains the
composed scene. The 320x180 frame is handed off in 450 batches of 128
pixels to NEON (128 concurrent per-lane color operations in each batch),
then to a double-buffered scanout system. The 1280x720 lab input timing is
used to present a 4x scaled result; it is not 720p native rasterization.

## Ray-shadow TTU
The rotated 3D cube vertices are sent to a dedicated TTU. One shared
serial Möller–Trumbore intersection engine tests 280 ground sample rays
(40x7) against up to 12 animated cube triangles per scene. Successful
tests form a dynamic 8x8-pixel-per-sample hard-shadow mask, composited only
where the ground remains visible. Tests are not pre-baked 2D shadows;
the precomputed ground sample **locations** ROM is not a hit-mask.

TTU is not generic ray tracing: no multiple bounces, reflections, BVH
traversal in the current active datapath, denoising or texture material
evaluation. It does not use 128 TTU ALUs; the 128 lanes belong to NEON.

## Timing closure method
Digital project gates identified logic/routing issues, then Quartus
synthesis and TimeQuest identified combinational critical paths. Source
changes separated primitive preparation, projection multiplication and
HUD pixel selection into registered stages while preserving video
synchronization and a nominal input period of 13.470 ns (about 74.24 MHz).
No false-path or multicycle exception was added to conceal setup failures.
The current evidence reports +1.332 ns setup in Slow 100C; more corners and
external I/O constraints must still be checked.

## What is NOT part of this Beta
UV texture interpolation and sampling on the live cube, a programmable
IEEE-754 FP32 pixel shader, generic shader ISA/driver, Tiny RPG asset
loading, PCIe/VRAM and sustained real-world 60 unique FPS qualification
remain future work. Other exploratory modules in historical snapshots do
not become "integrated" by residing in the repository.

## Experimental history in one technical narrative
Starting from digital counters and physical color diagnostics, the system
introduced scene commands, triangle geometry, clock-domain video, depth,
double-buffered 3D composition, verified 128-lane SIMD color processing,
and measured/counted rendering events. A registered perspective projector
and pipelined HUD addressed observed TimeQuest failures. The present TTU
integrates genuine 3D intersections without increasing the FPGA's limited
framebuffer budget. Mathematical oracles, RTL simulation and fitted
reports are distinct proof levels; each is recorded in VERIFICATION.md.

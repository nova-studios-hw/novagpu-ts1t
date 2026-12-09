# NovaGPU TS1T 1.0 Beta 2 — Real TTU integration candidate

**Status: CANDIDATE, not hardware qualified.** Derived from the working
Beta 1 Timing Fix project (`lane_v10_beta1_timingfix`), which the user reported
running on C10 Video. The parent physical build had successful Quartus Fitter,
22,725 LEs, 3,283,200/3,981,312 logical RAM bits, 427/576 9-bit DSP
multipliers and Slow 100 C setup WNS +1.141 ns at 13.470 ns.
These parent results DO NOT transfer automatically to Beta 2.

## What actually changed

1. The real 3D projector exports signed rotated world-space X, Y and Z for
   the eight cube vertices. The screen-space projection, division and
   flat-Lambert lighting retain their previous algorithm.
2. A new physical instance of `ttu_triangle` (serial/pipelined signed
   Moller-Trumbore) is wired into `nova_v10_beta2_ttu_shadow`, which receives
   those same moving world-space vertices. This is real ray/triangle geometry:
   a shadow bit requires a positive-distance 3D intersection with one of the
   twelve cube triangles, not an overlap with a pre-projected 2D silhouette.
3. 40 x 7 ground samples (8 x 8 output pixels per sample) use an
   inverse-perspective lookup ROM of 280 ground-world positions. Every new
   rendered frame traces 280 rays in the direction (+96,+200,-100) from the
   scene's ground plane Y=-280. Each ray traverses a maximum of 12 triangle
   tests; any hit terminates early. A new shadow mask is written in RTL.
4. The renderer waits until ALL ray results are ready, skips Alpha 4's two
   *fake* projected shadow triangles, draws the remaining twelve cube triangles
   with the existing perspective-correct reciprocal Z-buffer, then composites
   the ray-traced hard shadow only where the pixel is still uncovered ground.
5. That complete 320x180 RGB565 frame passes through **the original 128
   physical NEON SIMD lanes**, sequential 128-pixel tile staging/retirement,
   two-frame 320x180 video SRAM, synchronized VSYNC swap and 4x 720p scanout.
6. The HUD heading is `NOVA GPU BETA2 RT` and its `RT:` counter now denotes
   actual ray-shadow ground pixels written; the numeric value is hexadecimal.
   `FPS P` and `FPS R` remain real clock-domain counters, not video-file FPS.

### Honest limitations

- TTU throughput is **one serial ray request at a time**, with a single
  pipelined Moller-Trumbore ALU. The 128 NEON pixel ALUs are genuinely parallel
  for color processing; they are NOT 128 ray-tracing engines.
- Shadow is **hard**, computed at only 280 samples/frame and held across 8x8
  blocks. Edges may appear jagged. No reflected rays, AO, multiple bounces,
  BVH acceleration, external scene input, denoising, HDR or path tracing.
- The ROM stores only **ground sample coordinates**, not prebaked shadows.
  Each mask is determined afresh by rotated vertices and mathematical
  ray/triangle tests. `beta2_shadow_phase*.hex` are TEST EXPECTATIONS only,
  never used by the synthesis data path.
- The shadow light vector follows the fixed Lambert directional-light vector.
  The original projected-triangle dark patch is disabled.
- The two required remaining Beta subsystems, a **UV texture sampler on cube
  surfaces** and **fully programmable IEEE-754 FP32 shaders on live pixels**,
  are NOT yet in the active data path. Historical TMU/FP32 modules found in
  the repository do not count as integration. Tiny RPG is NOT configured.
- At high RAM/DSP utilization, fitting or timing may regress. Do not silently
  relax the 13.470ns period or label the Beta as ready for the 1.0 final release.

## Tests to run on Windows with OSS CAD Suite

From the unpacked project's ROOT:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
. C:\oss-cad-suite\environment.ps1
python scripts/v10_beta2_qa.py
```

The test runs: historical Alpha 4 mathematical reference, 16 yaw phases of
independent Moller-Trumbore ray oracle, two distinct mask/vertex golden tables,
4 RGB565 NEON mode references for 57,600 pixels, direct two-phase TTU Verilog
simulation, complete board RTL elaboration, a full-frame 3D→TTU→Z→128 NEON→
VSYNC framebuffer→720p simulation and Yosys hierarchy/check.

**Red gates:** Digital PASS only when FAIL=BLOCKED=0; compilation in Quartus
24.1 Lite; Slow/Fast setup/hold and recovery/removal/pulse checks; physical
C10 Video validation; and actual GPU render FPS. If digital tests fail, do
not program this `.sof` as a successful release.

## Exactly one Quartus project

`boards/fpga_vision/lane_v10_beta2.qpf`

Its sole associated QSF is `boards/fpga_vision/lane_v10_beta2.qsf`.
Its unchanged constraints are `boards/fpga_vision/lane.sdc`.
The RGB565 texture/staging RAM, Z RAM, 128 parallel pixel ALUs and double
framebuffer are retained. No historical `.qpf` files are present anywhere
in this distribution, including the archived versions directories.

The `beta2_ground_origins.hex` ROM **must remain in the same directory as the
.qpf file** when Quartus is opened/compiled. Its existence is checked by QA.

## Why this isn't a release-ready universal GPU

To call the coming 1.0 *final* a working programmable GPU, the Beta must also
prove live surface UV interpolation and sampler correctness, a programmable
FP32 shader with numerical oracle and visible effects through NEON, a
command/asset interface, memory arbitration, closed multi-corner timing and
measured sustained FPS. A working rotating cube is useful evidence, but not
sufficient evidence for Tiny RPG support or a commercial GPU.

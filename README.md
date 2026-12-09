**⚠️ IMPORTANT / IMPORTANTE: 60 REAL FPS ARE NOT YET CONFIRMED. / LOS 60 FPS REALES TODAVÍA NO ESTÁN CONFIRMADOS.**

**The FPGA Vision demonstration is viewed through a webpage. We have NOT verified whether that page delivers a continuous 60-FPS live video stream or periodically refreshed images. We also have NOT independently established that NovaGPU renders 60 new, distinct scene frames per second.** The HUD has shown approximately 59–60 render/presentation counts, and the video interface operates with a nominal 1280×720/60 Hz scanout cadence, but neither proves 60 distinct rendered frames or smooth motion. Screen recordings can contain repeated frames. The cube also currently rotates through a limited set of discrete orientations.

**COMMUNITY HARDWARE VALIDATION WELCOME: If you own a suitable FPGA board and video-output hardware, please try reproducing this Beta on a physical setup and share independently captured results.** See [How to test on a physical FPGA](#community-physical-fpga-testing). This is an invitation to voluntary, credited technical verification—not a claim that the design is plug-and-play on every board.

---

<div align="center">

# NovaGPU TS1T — Experimental FPGA GPU · Beta

**Real 3D rasterization · 128 NEON pixel lanes · Triangle-ray shadow TTU · 720p output**

**Verified digital tests: 22 PASS / 0 FAIL / 0 BLOCKED** · **Cyclone 10 LP implementation: Successful**

</div>

NovaGPU TS1T is an independent, research-oriented graphics pipeline written
in Verilog RTL. This repository presents **the currently demonstrated
Beta**, not a commercial graphics card, a universal GPU or a claim of
sustained 60 unique rendered frames per second. Its active FPGA target is
the Intel Cyclone 10 LP `10CL120ZF484I8G` in the **FPGA Vision C10 Video
remote laboratory**.

![NovaGPU Beta ray-shadow demonstration](media/fpga-vision/beta-ray-shadow-preview.jpg)

**[Watch the cropped ray-shadow experiment](media/fpga-vision/beta-ray-shadow.mp4)** ·
**[Watch the cropped 3D/HUD experiment](media/fpga-vision/beta-3d-hud.mp4)**

The recordings show the experiment area only (no browser tabs, bookmarks,
address bar or desktop). They were captured through a remote webpage, not
directly from the FPGA video interface; repeated captured images are
possible. **FPGA Vision is an independent testing facility and has not
sponsored, partnered with, reviewed or endorsed NovaGPU.**

## Demonstrated hardware path

```text
Rotated 3D cube / 12 triangles
  |-- Perspective projector --> rasterizer + 9-bit Z-buffer
  |-- 3D world vertices --> TTU ray/triangle intersection
                                  | 280 ground shadow samples per frame
                                  v
                            dynamic shadow mask
  \------------------ scene color + shadows ------------/
                          |
                  128 NEON SIMD color lanes
                          |
                dual 320x180 RGB565 framebuffer
                          |
                  4x scanout to 1280x720
                          |
               FPGA Vision C10 video receiver
```

128 NEON lanes operate in parallel **on the 128-pixel staging groups**;
loading and writing a group remain sequential. The TTU uses a **single
shared intersection engine**, not 128 ray-tracing cores. No PCIe, external
VRAM or generic GPU command processor is demonstrated here.

## Current evidence (9 December 2026)

| Check | Result | Interpretation |
|---|---:|---|
| Independent digital/RTL QA | **22 PASS / 0 FAIL / 0 BLOCKED** | Tests run in the developer's Windows OSS CAD Suite |
| Quartus Prime Lite 24.1std.0 | **Flow Successful** | Top `lane`, revision `lane_v10_beta2` |
| Logic elements | 25,391 / 119,088 (21%) | Fitted device resources |
| Registers | 16,463 | Fitted device resources |
| Memory bits | 3,283,200 / 3,981,312 (82%) | High memory occupancy |
| Embedded 9-bit multipliers | 431 / 576 (75%) | High DSP occupancy |
| Setup Slow, 1000mV, 100C | **+1.332 ns** | Worst of 20 reported setup paths |
| Hardware demo | **3D cube and shadow observed** | Remote lab screen capture, not raw 60 Hz video |
| All timing corners | **Not fully certified** | Verify Slow/Fast, I/O paths and uncovered constraints |
| Sustained, unique GPU frames/s | **Not independently certified** | HUD shows rates, but scanout and render cadence must be distinguished |

The 13.470 ns constraint is retained; **successful fitting alone does not
establish comprehensive board-level timing**. The true result is a
constrained experimental demonstration, not an ASIC PPA projection.

## Community physical FPGA testing

**We would appreciate independent tests from FPGA developers.** We currently observe the renderer through the FPGA Vision web lab, where the output may be presented as occasional image captures rather than a full live feed. A local monitor or a real 60-FPS hardware capture would help distinguish (1) the physical video scanout rate, (2) how often the renderer completes a frame, and (3) how often a genuinely new scene is displayed.

**Will a physical board connected to a 1280×720 monitor work? Only if the electrical interface and timing are made compatible.** The current top-level RTL was designed for the FPGA Vision C10 Video setup. It receives an external pixel clock and video timing signals (`clk`, `de_in`, `hs_in`, `vs_in`) from the laboratory, and outputs parallel 8-bit R/G/B plus `de_out`, `hs_out`, `vs_out`, and `clk_o`. It **does not itself generate HDMI, DisplayPort or VGA signaling or independent 720p timing**. Simply loading the `.sof` onto an arbitrary FPGA with an HDMI connector, or connecting the 3.3-V parallel RGB pins directly to an HDMI socket, **will not work and may damage hardware**.

For a local physical test, use the same supported device and wiring as the laboratory **or** port the design to your board: adapt the QSF pinout/device; provide the required nominal 74.25 MHz pixel-clock and 1280×720 timing source; supply a correctly specified parallel-RGB-to-monitor interface (for example, an appropriately designed bridge/transmitter); verify I/O voltages, polarity and setup/hold constraints; then recompile, rerun all digital QA and check every applicable TimeQuest corner. Other FPGAs need a new resource/timing assessment; the current binary is not portable.

Please report your board model, pin/clock/video interface, exact source commit, Quartus/EDA tool versions, QA counts, fitted resources, timing reports, and the resulting video or raw capture. Ideally, record independently measured pixel-clock/refresh timing **and** unique completed/presented frame IDs or hashes. A recording encoded at 60 FPS is not enough by itself: it may repeat the same source image many times. A visibly discrete 16-pose rotation is not itself proof of a broken 60-Hz video signal. We welcome failed experiments and bug reports too, as long as observations are clearly separated from hypotheses.

**Source-use permission:** the [evaluation license](LICENSE) allows non-commercial personal study, simulation, synthesis and hardware evaluation; it does **not** permit integrating NovaGPU RTL into another project or redistributing modified source without separate permission. Any external board adaptation should be used within those evaluation terms.

## Quick start

1. Install **Python 3**, **OSS CAD Suite** (Icarus Verilog / Yosys), and for
   FPGA programming **Intel Quartus Prime Lite 24.1std** with Cyclone 10 LP support.
2. On Windows PowerShell enter the cloned project root and initialize OSS CAD Suite:

   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
   . C:\oss-cad-suite\environment.ps1
   python scripts/v10_beta2_qa.py
   ```
3. Only when digital gates pass, open **the sole active Quartus project**:
   `boards/fpga_vision/lane_v10_beta2.qpf`.
4. Run **Processing → Start Compilation** and inspect TimeQuest in Slow/Fast
   and board-level I/O constraints before programming.
5. Use a compatible authorized Cyclone 10 LP lab/board to load the newly
   generated `output_files_v10_beta2/lane_v10_beta2.sof` (do not expect
   that binary to be in this repository).

**[Detailed build tutorial](docs/BUILD_AND_TEST.md)** ·
**[Architecture and evolution](docs/ARCHITECTURE.md)** ·
**[Verification evidence](docs/VERIFICATION.md)** ·
**[Test videos and provenance](docs/VIDEOS.md)** ·
**[Limitations and roadmap](docs/ROADMAP.md)**

## Development process

The architecture progressed from small RTL/FPGA diagnostics through triangle
rasterization, scene movement, perspective and depth, to registered
pipelines, synchronized double buffering, 128-lane SIMD output and finally
dynamic world-space ray-triangle shadow tests. Each physical timing issue
led to a new registered stage and rerun of digital and FPGA checks.
That learning process does **not** establish theoretical claims about
efficiency, graphics quality, generality, or competitive performance.

Earlier independent research material is retained intact under
[`archive/original-before-beta/`](archive/original-before-beta/README.md).
Historical claims there are archival and are **not current Beta evidence**.
The development laboratory retains detailed milestone history; this public
overview deliberately focuses on the demonstrated Beta.

## Source-use rights and provenance

Current Beta source is provided for **studying and testing, not for reuse in
other projects**. See [LICENSE](LICENSE). This is source-available rather
than OSI open-source. Earlier publicly distributed MIT material **retains
its existing MIT grants**, including copies preserved in the archive.
Third-party notices, including those supplied with the FPGA lab environment,
remain independent. RTL prototypes were developed and reviewed with
AI assistance; mathematical/HDL tests and owner-provided Quartus/lab
observations are recorded separately.

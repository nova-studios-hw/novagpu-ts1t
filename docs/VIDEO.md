# NovaGPU TS1T 1.0: video and framebuffer subsystem

## Timing and interface

The board top uses an autonomous scanout on the existing 74.25 MHz input clock; `clk_o=clk`. It generates positive HS/VS and DE with 1,650 x 750 total clocks/lines: horizontal 1,280 active + 110 front porch + 40 sync + 220 back porch; vertical 720 active + 5 front porch + 5 sync + 20 back porch. There are 1,237,500 clocks per nominal 60 Hz frame. The clock period is 13.468 ns. This is a parallel RGB video interface, not a standalone HDMI PHY. The physical receiver's capture cadence is not an independent measure of render throughput.

The 640 x 480 logical picture is centered in a 960 x 720 area: x=160..1119 inclusive. Within that area the exact nearest-neighbor mapping is `sx=floor(2*(x-160)/3)`, `sy=floor(2*y/3)`. The left and right bars are each 160 pixels. Row/column phase counters use the 0,0,1,2,2,3 sequence; there are no new division/multiplication operations in scanout. The 20-bit address reaches at most 614,399, the last index of the double-buffer memory.

## Presentation and isolation

Incoming DE/HS/VS are not used to position outgoing pixels. Input x/y counters exist only for the command receiver. This separation prevents missing input lines or input VS events from changing the display position or triggering presentation. `scan_x` is 11 bits, `scan_y` is 10 bits. Reset starts at x=0,y=720 in blanking. The first active region follows the normal blanking sequence; if no frame is ready it is black. The output remains active as long as the physical pixel clock remains available.

The render core writes the back surface using the pipelined writer (`we0/we1/we2`). The DRAIN state and write-pipeline completion prevent premature publication. The swap requires x=0,y=720, PRESENT state and no outstanding/new tile write. Only the front surface is scanned; if a new image is not complete, repeat the previous one. Read address/control, synchronous RAM read, palette and registered RGB/DE/HS/VS are aligned. HUD and diagnostic pattern use the same output coordinates/pipeline.

The inferred M9K memory has 614,400 x 4 entries, two 307,200-pixel surfaces. The Fitter reports 300 M9Ks for this framebuffer and 360 total. No full-frame depth buffer is allocated; depth is resolved locally within the 16 x 16 tile. The 16-code palette limits contrast; even distinct texture samples may quantize to the same output color. Greater color precision would require a new resource and timing assessment.

## Command reception and shadow stability

A long inactive-DE interval (4,096 clocks) reacquires the input origin, and an appropriate VS edge in blanking is also accepted. A single missing line does not meet the long-blank threshold. CRC checks complete packets before publication of a new scene bank. No input synchronization lock is required to display a finished framebuffer. The input scheme assumes ordinary 720p blanking intervals; the electrical signal itself has not been recorded.

AFA keeps the ROM animation sampling, but uses a fixed sample index and phase reset for an external scene. MVU uses the current visibility mask for both host inputs. This avoids time-varying sample phase for a fixed scene without freezing the startup animation. Ordered 4 x 4 shadow dithering is an intentional local effect, not whole-frame scanout banding.

## Diagnostic and physical evidence

Switch `enable_in(0)` selects the RGB diagnostic pattern independently of the renderer. It is synchronized and latched in blanking. OFF selects normal rendering. The other switches have no new assigned function. The physical video shows a checker-textured cube, a continuous red ground surface, a shadow and this diagnostic pattern. The capture is not a cycle-accurate trace; neither every rendered frame nor the electrical cause of all previously observed image corruption can be certified from it.

Independent software model: 52 complete output frames and 47,923,200 compared pixels, with four reset offsets, bank alternation, input interruption, invalid CRC and changed input sync polarity. No mismatches were reported. An independent geometry oracle finds 58,880 ground pixels, no diagonal gap and 54,524 interior pixels suitable for HDL checking. These are software results, not sampled physical pins or proof of RTL raster accuracy. See the regression plan in [VALIDATION.md](VALIDATION.md).

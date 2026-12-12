# NovaGL 1.0: C graphics API and NGP1 protocol

## What the driver is

NovaGL is a small user-space C library that implements selected OpenGL 1.1-style fixed-function calls. Applications explicitly include `driver/novagl.h` and link `driver/novagl.c`. The library maintains one context, two matrix stacks, material and UV state, and a bounded triangle list. It transforms model-space vertices on the host and sends geometry, projection, material and texture data to the FPGA. The FPGA performs projection, clipping, rasterization, depth testing, texture sampling, shadow visibility and presentation. The JPEG is a command transport, not a pre-rendered image.

There is no system OpenGL ICD, WGL, GLX, EGL, Mesa integration, arbitrary application compatibility, kernel driver, PCIe transport or Khronos conformance certification. The portable AXI4-Lite top has a separate MMIO interface described in [ARCHITECTURE.md](ARCHITECTURE.md).

## Public functions and implemented semantics

| API | Implemented behavior |
| --- | --- |
| `novaInit()` | Resets the single global context, matrix stacks, errors, white texture, color and triangle list. |
| `glMatrixMode` | Selects `GL_MODELVIEW` or `GL_PROJECTION`. Each stack holds 32 matrices. |
| `glLoadIdentity`, `glLoadMatrixf`, `glMultMatrixf` | Column-major inputs; multiplication is current times incoming. |
| `glPushMatrix`, `glPopMatrix` | Stack copy and restore; detects overflow/underflow. |
| `glTranslatef`, `glRotatef`, `glScalef` | Affine transformations; rotation is in degrees. |
| `glOrtho`, `glFrustum` | Projection matrix construction, with parameter checks. One projection per scene list. |
| `glColor3f` | Clamps to [0,1], quantizes to RGB565. Flat color from last vertex of each assembled primitive. |
| `glBegin`, `glVertex3f`, `glEnd` | Immediate assembly of `GL_TRIANGLES` or `GL_QUADS`; quads split into (0,1,2) and (0,2,3). Incomplete primitives discarded. Modelview must be affine. Maximum 14 triangles. |
| `glEnable`, `glDisable` | Only `GL_TEXTURE_2D`; shared setting for the scene. |
| `glTexCoord2f` | Fractional s/t, each quantized to 8 bits. Perspective interpolation in hardware; wrap seams have limitations. |
| `glTexImage2D` | 2D, level zero, RGB, unsigned byte, 16 x 16, zero border. Converts to RGB565. Upload before geometry. |
| `novaMaterial(caster,receiver)` | Sets casting and receiving flags. Export orders casters before other triangles; maximum 12 casters. |
| `novaExposure(rgb)` | Three-bit exposure/color-bias control, 0..7. |
| `glGetError` | Reads and clears the first saved error; enum, value, operation, stack or capacity errors. |
| `novaWriteScene(path)` | Serializes exactly 1,536 bytes; 1 on success, 0 on invalid state/geometry, range or I/O failure. |

Depth testing (LESS) and tile clear are internal to the renderer. No `glClear`, `glDepthFunc`, `GL_DEPTH_TEST` enable toggle, lighting/normal API, blending, vertex arrays, texture objects, multitexture, mipmaps, GLSL or multiple contexts. The output palette is indexed, four bits per pixel; RGB565 texture precision is not the display precision.

## Build and submit a scene

With a C compiler and Python 3 (Pillow):

```sh
cc -std=c11 -O2 -ffp-contract=off driver/novagl.c driver/demo.c -lm -o demo
./demo scene.bin
python driver/scene_to_jpeg.py scene.bin scene.jpg
```

Windows: use `gcc` and `demo.exe`, or the MSVC batch in `tests/build_driver.cmd`. The shipped `driver/cubo.jpg` is already encoded: SHA-256 `b1c7e19b6aaf29e8390be9e30e17a38226ae986683e2615a31b2f9a6c1d44a2c`. Use C10 normal/CX1, upload it as an input JPEG, then refresh the captured output. Do not scale, crop or recompress command images. The converter writes high-quality JPEG without chroma subsampling and decodes it again to check all 12,288 sampled bits. That validates the local file, not the electrical input path. The supplied cube scene has a fixed 24-degree pose, 12 caster triangles, two ground triangles and one checker texture. `tests/demo_scene_b.c` creates another scene; its JPEG is `resultados/escena_b.jpg`.

## NGP1 wire format

24 rows of 512 bits each, 64 bytes per row, 1,536 bytes total. Rows are serialized MSB-first; field offsets below count from each row's LSB. On the 1280 x 720 active input, a bit is encoded into a 2-pixel-wide cell replicated vertically for four lines. The receiver samples R[7] at x=1,3,...,1023 and y=2,6,...,94. Unused image area is black.

| Row(s) | Contents |
| --- | --- |
| 0 | 16 FP32 projection matrix elements in row-major serialized order, element zero at bits 31:0. |
| 1-14 | 287:0 nine FP32 XYZ values; 303:288 RGB565 color; 447:304 nine signed 16-bit caster coordinates scaled by 64; 448 receiver; 451:449 exposure; 463:452 reserved; 511:464 six 8-bit UV values. |
| 15-22 | 32 RGB565 texels per row, 256 total; first texel at bits 15:0. |
| 23 | 511:480 magic `0x4E475031`; 479:448 control (7:4 caster count, 3:0 triangle count, upper bits zero); 447:416 CRC; remaining padding. |

The CRC uses polynomial `0x04C11DB7`, initial `0xFFFFFFFF`, MSB-first, no reflection and no final XOR. It covers rows 0-22 and the first eight bytes of row 23 (1,480 bytes). This detects errors; it is not cryptographic authentication. The receiver (`rtl/nova_scene_link.v`) writes the inactive scene bank, checks magic/counts/CRC, and marks it pending only on success. Activation occurs at the render boundary (`POSE`); an invalid or incomplete packet must not replace the current scene. An occupied pending bank may cause incoming repeated packets to be skipped. No per-frame acceptance rate is guaranteed.

Caster ranges: the exporter rejects nonfinite coordinates, absolute vertex coordinates above 2047, caster coordinates above 63 in absolute value, and caster Y quantization <= -77 or > 307. The directional shadow projection and receiver footprint are calibrated to the sample scene; arbitrary lighting is not implemented. A new application must respect those limits and the single projection/texture per scene.

## Evidence

The supplied software log records successful C API tests, byte-identical regeneration of the sample packet, exact JPEG sample bits, valid CRC for A and B and rejection by an independent CRC oracle. The physical recording shows a textured cube and diagnostic output; the same-SOF A/B comparison and bad-CRC hardware test remain open. The included integration testbench exercises these cases but has no new recorded HDL PASS. See [VALIDATION.md](VALIDATION.md).

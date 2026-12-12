# NovaGL 1.0 — graphics API and transport

NovaGL is a custom user-space C API with selected OpenGL 1.1-style fixed-function calls, not a Khronos-conformant OpenGL implementation, system driver or drop-in library. Applications explicitly link `driver/novagl.c` and include `driver/novagl.h`. The host transforms modelview vertices and packages projection, geometry, material, UV and texture; the FPGA renders the resulting primitives.

| Functions | Implemented semantics |
| --- | --- |
| novaInit, glGetError | Single global context initialization and first-error retrieval/clear |
| glMatrixMode, glLoadIdentity, glLoadMatrixf, glMultMatrixf | Modelview/projection, column-major API, current times new matrix |
| glPushMatrix, glPopMatrix | 32-entry matrix stacks, overflow/underflow checks |
| glTranslatef, glRotatef, glScalef, glOrtho, glFrustum | Affine transforms and projection construction |
| glBegin, glVertex3f, glEnd | Triangles/quads; quads split into two triangles, 14 triangles maximum |
| glColor3f, novaMaterial, novaExposure | RGB565 flat color, shadow caster/receiver flags, three-bit exposure |
| glTexCoord2f, glEnable, glDisable, glTexImage2D | One RGB 16 x 16 level-zero texture, 8-bit UV, RGB565 storage |
| novaWriteScene | Writes 1,536-byte NGP1 scene packet |

Depth LESS and tile clear are internal; blending, arbitrary shaders, lighting/normal API, multiple texture objects, multiple contexts, WGL/GLX and general application compatibility are not implemented.

```sh
cc -std=c11 -O2 -ffp-contract=off driver/novagl.c driver/demo.c -lm -o demo
./demo scene.bin
python driver/scene_to_jpeg.py scene.bin scene.jpg
```

The command image is not a screenshot. It encodes 24 rows of 512 bits, MSB-first, in 2-pixel-wide cells replicated across four lines. Input samples R[7] at x=1,3,...,1023 and y=2,6,...,94. Row 0 contains 16 FP32 projection elements; rows 1–14 contain XYZ FP32, RGB565 color, quantized caster coordinates, receiver/exposure and UV; rows 15–22 contain 256 RGB565 texels; row 23 contains NGP1 magic 0x4E475031, counts, CRC and padding. CRC polynomial 0x04C11DB7, initial 0xFFFFFFFF, MSB-first, no reflection/final XOR; covers 1,480 bytes. A complete valid packet becomes pending and activates at a render boundary. Invalid/incomplete packets must not replace the active scene. At most 12 casters; repeated packets may be skipped while a pending bank is occupied.

The original cube JPEG has 12,288 sampled bits. Its checksum is b1c7e19b6aaf29e8390be9e30e17a38226ae986683e2615a31b2f9a6c1d44a2c. Do not crop, recompress or resize. The 24-degree host scene uses a checker texture. The alternate and intentionally invalid CRC images support same-SOF physical tests, which remain open.

# NovaGL: driver de usuario y protocolo de escenas

## Modelo de ejecución

`driver/novagl.h` declara la API C; `novagl.c` mantiene un contexto global, matrices y hasta 14 triángulos. `demo.c` demuestra cómo una aplicación genera una escena con esa API. No es un driver de kernel, ni reemplaza `opengl32.dll`, ni conecta un ejecutable de OpenGL arbitrario. El programa llama y enlaza explícitamente NovaGL. Los comandos se serializan en un archivo binario que se convierte a una imagen de entrada al laboratorio; el GPU procesa las primitivas y genera los píxeles. No confundir la foto de entrada (datos) con la salida renderizada.

## API y semántica

| Funciones | Contrato implementado |
|---|---|
| `novaInit()` | Reinicia estado, matrices identidad, textura blanca, color blanco, errores y lista. |
| `glMatrixMode(GL_MODELVIEW/GL_PROJECTION)` | Selecciona una pila de 32 matrices (incluye identidad inicial). |
| `glLoadIdentity`, `glLoadMatrixf`, `glMultMatrixf` | Matrices de entrada columna mayor; la multiplicación usa matriz actual × nueva. |
| `glPushMatrix`, `glPopMatrix` | Pila por modo; detecta overflow/underflow. |
| `glTranslatef`, `glRotatef`, `glScalef` | Transformaciones afines de modelo. Rotación en grados. |
| `glOrtho`, `glFrustum` | Construyen matrices de proyección; frustum exige near/far positivos. Una proyección por lista. |
| `glColor3f` | RGB565, clamped 0..1. Color plano del último vértice de cada primitiva. |
| `glBegin(GL_TRIANGLES/GL_QUADS)`, `glVertex3f`, `glEnd` | Ensamblaje inmediato. Modelo afín en C, triángulos XYZ FP32 al GPU. Quads → (0,1,2) y (0,2,3). Primitiva incompleta se descarta; máximo 14 triángulos. |
| `glEnable`, `glDisable` | Solo `GL_TEXTURE_2D`; estado de textura común a la lista. |
| `glTexCoord2f` | Parte fraccional de s/t, cuantizada a 8 bits (repeat), interpolación perspectiva con límites en costuras. |
| `glTexImage2D` | Solo target 2D, nivel 0, RGB, tipo unsigned byte, 16×16, borde cero. Se carga antes de geometría; convierte a RGB565. |
| `novaMaterial(caster,receiver)` | Marca emisor/receptor de sombra. El driver ordena emisores al comienzo, máximo 12. |
| `novaExposure(rgb)` | 3 bits para sesgo R/G/B de NEON; 0..7. |
| `glGetError` | Devuelve y limpia el primer error almacenado. Enum, valor, operación, stack y capacidad. |
| `novaWriteScene(path)` | Serializa 1.536 bytes; 1 éxito, 0 si error, límites, matriz inválida o IO. |

El raster implementa profundidad LESS siempre activa; no existe API `glDepthFunc`, `glEnable(GL_DEPTH_TEST)` ni `glClear` en este perfil. El núcleo borra cada tile. No blending, normales/iluminación de OpenGL, multitextura, mipmaps, buffers de vértices, GLSL, contextos múltiples, WGL/GLX, ventanas o intercambio por sistema operativo. El objetivo de compatibilidad es **un subconjunto de llamadas** OpenGL 1.1, no conformidad oficial.

## Aplicación de ejemplo y compilación

Desde la raíz con GCC y Python (Pillow):

```powershell
python -m pip install Pillow numpy
gcc -std=c11 -O2 -ffp-contract=off driver/novagl.c driver/demo.c -lm -o demo.exe
.\demo.exe escena.bin
python driver/scene_to_jpeg.py escena.bin escena.jpg
```

Con Visual Studio se puede usar `tests\build_driver.cmd` (genera PNG de referencia) y convertir el paquete generado mediante `scene_to_jpeg.py`. En Linux usa `cc ... -o demo` y `./demo escena.bin`. `driver/cubo.jpg` es el fichero original exacto, **no hace falta regenerarlo**. Su SHA256 es `b1c7e19b6aaf29e8390be9e30e17a38226ae986683e2615a31b2f9a6c1d44a2c`. El nuevo conversor guarda JPEG de calidad 100, sin submuestreo, lo vuelve a decodificar, comprueba los 12.288 bits y rechaza CRC inválido. No reescalar/recomprimir en otra aplicación. No garantiza que la ruta física de vídeo preserve cada bit; esa comprobación necesita la placa.

El cubo de referencia contiene seis quads (12 triángulos), suelo de dos, textura 16×16 con alternancia 220/255, proyección fija, giro de modelo de 24° y exposición 4. `tests/demo_scene_b.c` crea otra pose/geometría/material; se entrega `resultados/escena_b.jpg`. Cambiar de escena no requiere recompilar el SOF. Para una aplicación nueva, usar la misma secuencia API, respetar los límites de emisores y una proyección/textura por paquete. La luz y el rectángulo de sombra están calibrados para la escena de referencia: nuevas proyecciones requieren recalibración, no se garantiza una sombra general.

## Especificación NGP1 (inmutable respecto a etapa 19)

24 filas × 512 bits = 1.536 bytes. Cada fila se guarda MSB primero. Dentro de una fila los offsets de bits de campos son desde LSB; el exportador `put()` almacena cada campo en orden adecuado. El vídeo codifica cada bit en una celda de dos píxeles, replicada cuatro líneas. El receptor toma el bit 7 de R en x=1,3,...,1023 y y=2,6,...,94. El resto de la imagen está negro. Origen activo (0,0), 1280×720.

| Filas | Campos |
|---|---|
| 0 | 16 FP32 matriz de proyección en orden por filas, elemento 0 bits 31:0. |
| 1–14 | Un triángulo por fila: [287:0] nueve FP32 XYZ, [303:288] RGB565, [447:304] nueve signed 16 (XYZ en 1/64 para TTU), [448] receptor, [451:449] exposición, [463:452] reservado, [511:464] seis UV de 8 bits (u0,v0,u1,v1,u2,v2). |
| 15–22 | 32 texeles RGB565 por fila, primero en bits 15:0; total 256. |
| 23 | [511:480] magic `0x4E475031` NGP1; [479:448] control (número de emisores bits 7:4 y triángulos bits 3:0, resto cero); [447:416] CRC; resto relleno. |

CRC no reflejado, polinomio 0x04C11DB7, inicial FFFFFFFF, sin XOR final. Procesa las primeras 23 filas y los ocho primeros bytes de la fila final. Cubre 1.480 bytes. `nova_scene_link` recibe en banco trasero, acepta solo el magic/conteos/CRC válidos y pone `pending`. Cambia su banco en POSE; una escena nueva no modifica el render a mitad de trabajo. Si el banco pendiente está ocupado, se descartan nuevas entradas hasta que pueda recibir otro paquete; no se promete aceptar cada refresco. Un paquete incorrecto o incompleto no modifica la escena activa. La entrada estática se repite 60 veces por segundo según el laboratorio. RC1 no cambia el protocolo, el formato, los registros ni la máquina de CRC.

El conversor valida la escena en disco; el oracle C++ prueba el control/CRC al simular entrada repetida, interrupción y paquetes alterados, pero la comprobación del módulo HDL y de la activación física está pendiente. `tests/tb_lane_scenes.v` está preparado para comparar el framebuffer y los pines, incluyendo tres cuadros A iguales y escena B distinta. `tests/test_driver.c` fue ejecutado con GCC y pasó. No se demuestra que la captura fija del usuario confirmara inequívocamente la activación de A; la prueba A/B con un SOF único es necesaria.

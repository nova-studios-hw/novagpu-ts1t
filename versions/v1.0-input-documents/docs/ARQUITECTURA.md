# NovaGPU TS1T 1.0 RC1 — arquitectura e inventario

## 1. Perfil y límites verificables

El perfil físico utiliza un único reloj de píxel de 74,25 MHz recibido del laboratorio y lo reenvía por `clk_o`. La FPGA Cyclone 10 LP 10CL120ZF484I8G contiene 119.088 LE, 432 M9K (3.981.312 bits) y 576 multiplicadores de 9 bits. El SDC fija 13,468 ns. El proyecto no incorpora una PHY HDMI, PCIe o DisplayPort propia; la interfaz de placa es RGB paralelo y sincronismos. La placa de laboratorio aporta la conversión física. La salida interna es 640×480, no render nativo a 1280×720. El escalado mantiene 4:3 en una imagen de 960×720 con dos barras laterales de 160 píxeles. Los 60 refrescos/s son una cadencia nominal; 60 cuadros nuevos/s depende de completar cada render dentro de 1.237.500 ciclos.

## 2. Camino activo de la placa

```text
Aplicacion C / NovaGL -> registros de escena NGP1 -> JPEG -> RGB de entrada
 -> nova_scene_link (CRC, bancos, commit en POSE)
    | matriz, vertices FP32, materiales, UV, textura
    | caster XYZ cuantizado
    +-> TTU/BVH <- GIA, AFA, presupuesto, MPE/NEXUS/ROM coordenadas
    |      -> mascara 64 x 16 -> MVU -> filtro 512 x 64
    +-> TMU (matching) -> shader de material -> NEON FP32 MVP
           -> recorte homogeneo -> proyeccion -> binner 40 x 30 tiles
           -> UV/Z + textura RGB565 + sombra -> tile color/Z
           -> NEON SIMD 128 lanes -> PVA -> escritor 4 bits -> back RAM
           -> PRESENT + drenaje -> front RAM -> barrido 720p autonomo
           -> paleta/HUD -> RGB, DE, HS, VS y reloj de la placa
```

ROM de 256 poses (`pose.hex`, `faces.vh`, `indices.vh`) proporciona la escena inicial si no se ha activado un paquete. `coordinates.hex` contiene 1.024 coordenadas de rayos. En ROM la pose avanza por publicación efectiva; en host, la matriz y XYZ provienen del paquete. Las escenas externas se activan atómicamente en POSE, no en medio del dibujo. El protocolo no retorna a ROM por sí solo al dejar de transmitir: conserva la última escena válida hasta reset. El framebuffer también conserva el último cuadro completo mientras se genera el siguiente.

## 3. Tecnologías integradas y alcance real

| Tecnología | Implementación en la ruta física | Límites |
|---|---|---|
| NEON FP32 | `neon_fp32_v076`, `nova_v1_fp32_mvp3`: suma y multiplicación binary32, con redondeo al más cercano/par; 84 operaciones por triángulo (3×4×(4 MUL+3 ADD)); una ALU compartida y secuenciada. | No 128 ALU FP32 ni FMA; no se certifica IEEE-754 completo ni flags. Nombre interno, no tecnología Arm NEON. |
| NEON SIMD | `nova_v1_neon_simd128`: 128 caminos combinacionales RGB565 de sesgo saturado por canal, procesando media baldosa en paralelo. | Entero de color; no 128 núcleos CUDA/FP32. La exportación posterior sigue siendo secuencial. |
| TMU | `token_matching_unit`: empareja geometría/material por etiqueta de cara, 8 slots en lane, con contrapresión y timeout. | TMU en este proyecto significa Token Matching Unit, no la unidad de texturas. El sampler está en UV/raster. |
| Shader | `shader_cluster`: scheduler y `exec_unit`, operación 6 promedia los canales R/G de dos operandos; lane alimenta el mismo color para cada uno y conserva B. | No GLSL ni shaders programables desde la API; la transformación real es NEON FP32, no la matriz fija del shader. |
| TTU | `nova_shadow_visibility`: proyecta triángulos sobre invariantes de luz (1,3,-1), prueba aristas con ambas orientaciones, termina al primer bloqueador. Carga hasta 12 emisores. | Visibilidad direccional especializada; no ray tracing general, reflejos o GI. Receptor y max_t fijados. |
| BVH | `cube_shadow_bvh`: dos grupos de límites proyectados, descarta rayos fuera de rangos. Límites y etiqueta pasan por registros separados antes de LOAD. | Jerarquía conservadora pequeña, no SAH BVH general. |
| GIA | `gia_predictor`: predicción de velocidad constante, confianza basada en error; decide qué mitad de la rejilla se visita primero. | Cambia orden, no desplaza la geometría, no elimina muestras. |
| AFA | `afa`: LUT de onda/phase y desplazamiento de muestreo. RC1 solicita muestra en HOST_MATRIX; fase cero y coordenada 0 para paquetes sin tiempo. | ROM sigue animada. En host se preserva el muestreo determinista; variación de sombra de referencia debe medirse. |
| MPE | `nova_v1_mpe_prefetch`: prefetch por stride observado en lecturas de coordenadas. | No un controlador de VRAM completo. |
| NEXUS | `nexus_cache`: 16 líneas de caché en ruta MPE→ROM; transacciones ready/valid. | No memoria global coherente multicliente. |
| MVU | `mvu_interpolate`: mezcla bloques 8×8 de visibilidad consecutivos para ROM; para host utiliza la máscara actual en ambas entradas. | No generación de cuadros completos ni interpolación universal de movimiento. |
| Presupuesto | `budget_controller`: ventana 128 ciclos, parámetro RT_PERCENT=90, regula admisión de rayos. | No garantiza 60 FPS de escenas arbitrarias. |
| Filtro de sombras | `nova_shadow_filter`/`nova_alpha_ram`: cuatro puertos mediante copias de RAM, reconstruye 512×64 decisiones a partir de 1.024 muestras con interpolación bilineal y umbral ordenado 4×4. | Patrón fino intencional, no franjas grandes ni bordes desplazados. |
| Raster/Z | Recorte, perspectiva, binner, tiles 16×16, cobertura, UV, profundidad LESS, modulación RGB565 y sombra por material. DRAIN antes de cambiar triángulo/exportar. | Hasta 14 triángulos de entrada, 24 tras recorte en lane. Una textura 16×16 por escena. |
| PVA | `pva_color_v05`: LUT gamma de RGB565 (cuadrado entero). Se aplica después de NEON, antes de cuantizar a 4 bits. | La paleta reduce contraste de algunos materiales/texeles; no color de 24 bits en framebuffer. |
| Presentación | `lane.v`: escritor registrado, dos bancos, publicación solo al inicio de blank vertical y sin escrituras pendientes, scanout síncrono y HUD. | El reloj sigue dependiendo de la entrada física; no funciona si desaparece el reloj. |

## 4. Inventario de todos los ficheros RTL

| Archivo | Responsabilidad y ámbito |
|---|---|
| `afa.v` | Onda LUT y fase; físico. |
| `budget_controller.v` | Admisión rayos por ventana; físico. |
| `cube_shadow_bvh.v` | Cajas/límites proyectados; físico. |
| `gia_predictor.v` | Historial y predicción; físico. |
| `mvu_interpolate.v` | Mezcla/traslación de bloques; físico. |
| `neon_fp32_v076.v` | ALU FP32 secuencial; ambos. |
| `nexus_cache.v` | Caché de lectura ready/valid; ruta de coordenadas física. |
| `nova_scene_link.v` | Recepción NGP1, CRC, almacén doble de registros; físico. |
| `nova_shadow_filter.v` | RAM de cobertura y filtro 4×4; físico. |
| `nova_shadow_visibility.v` | TTU de luz direccional; físico. |
| `nova_v1_async_pixel_fifo.v` | FIFO asíncrono de píxeles para dominios gpu/pix; portable. |
| `nova_v1_axilite_to_mmio.v` | Interfaz AXI4-Lite hacia MMIO de 32 bits; portable. |
| `nova_v1_fp32_mvp3.v` | Multiplicación de matriz por 3 vértices; ambos. |
| `nova_v1_gray_counter_cdc.v` | CDC de contador Gray para diagnósticos; portable. |
| `nova_v1_host_control.v` | Staging MMIO, opcodes, estado/IRQ; portable. |
| `nova_v1_mem_fabric3.v` | Arbitraje de tres clientes de memoria externa; portable/ruta genérica. |
| `nova_v1_mpe_prefetch.v` | Solicitudes y caché de anticipación; físico y ruta de lectura portable. |
| `nova_v1_neon_simd128.v` | 128 celdas RGB565; ambos. |
| `nova_v1_scanout_stream.v` | Lectura framebuffer externo por stream; portable. |
| `nova_v1_stage10_recip_pipe.v` | Recíproco en pipeline para atributos; ambos. |
| `nova_v1_stage10_scan_scaler.v` | Escalador elástico por línea, 640→1280 horizontal x2 y vertical 3/2; portable (no el escalador físico 4:3). |
| `nova_v1_stage10_uv_pipe.v` | Cobertura, interpolación UV/Z, división perspectiva; ambos. |
| `nova_v1_stage8_binner.v` | Almacén triángulos y despacho por solapamiento de tile; ambos. |
| `nova_v1_stage8_fb_writer.v` | Escritura ready/valid en memoria externa; portable; lane usa sumidero local. |
| `nova_v1_stage8_hclip.v` | Recorte homogéneo y triangulación; ambos. |
| `nova_v1_stage8_project.v` | Proyección viewport, división, datos de triángulo; ambos. |
| `nova_v1_stage8_render_core.v` | Núcleo común de render y coordinación; ambos. |
| `nova_v1_stage8_uv_tile.v` | Color/Z local por tile, textura, NEON, DRAIN/export; ambos. |
| `nova_v1_stage9_divider.v` | División secuencial de enteros para geometría; ambos. |
| `nova_v1_ttu_scene_compact.v` | TTU de intersección general compacta y multiplicación serie; portable, distinta de la física. |
| `nova_v1_video_axis.v` | Formato de stream RGB/sideband; portable. |
| `nova_v1_video_port_mux.v` | Selección/encaminamiento de salida; portable. |
| `nova_v1_video_timing.v` | Temporización VGA/720p con underflow/mismatch; portable. |
| `novagpu.v` | Top portable con AXI-Lite, memoria, VGA/streams. |
| `pva_color_v05.v` | Curva de color por LUT; físico. |
| `shader_cluster.v` | Regfile, scheduler, ejecución de material; físico. |
| `token_matching_unit.v` | Emparejamiento de tokens; físico. |
| `lab/lane.v` | Top de laboratorio, controlador escena/rayos/textura/render, escritor y scanout. |

La existencia de un módulo en el proyecto no demuestra que esté físicamente instanciado. Los ficheros portable se incluyen y se prueban por separado; Quartus puede eliminar lógica no instanciada.

## 5. Memoria y presentación

Dos superficies de 307.200×4 = **2.457.600 bits**, 300 M9K según Fitter histórico. Una superficie se lee durante barrido, la otra se escribe. El writer registra `we0/we1/we2`, `row0=tile_y*640`, `offset1=row0+col0`, y `address2=offset1+bank1*307200`; después escribe `pixels[address2]` solo cuando `we2`. No se resetea la RAM entera, para preservar inferencia. El primer cuadro solo se marca visible al terminar y publicar. La profundidad 16 bits se resuelve dentro de cada tile, no se almacena por duplicado a tamaño completo.

El scanout lee `display_addr=front*307200+row_base+col`. En imagen, `row_base=640*floor(2*y/3)` y `col=floor(2*(x-160)/3)`. `col` máximo 639, `row_base` máximo 306.560, dirección máxima 614.399. Se lee RAM síncrona, se registra la salida y se registra RGB/paleta junto con DE/HS/VS y HUD. Conservar la fase de dos ciclos entre el muestreo de coordenadas y los pines. El HUD cuenta publicaciones, no mide estabilidad o rendimiento de aplicaciones.

Paleta: índice 0 es negro, índice 1 RGB (46,85,95), índices 2–15 expanden 2 bits de R, un bit G y un bit B. El writer reserva índice 1 para no borrar objetos oscuros no equivalentes al fondo. No se amplía a 5/8 bits en RC1: 2×307.200×5 son 3.072.000 bits solo de color, y el ajuste de bloques reales exige nueva síntesis. El damero 220/255 del JPG existe en el sampler pero ciertos colores se mapean al mismo índice.

## 6. Top portable y MMIO

`novagpu` tiene `clk` y `pix_clk` separados, esclavo AXI4-Lite, solicitud/respuesta de memoria externa y salidas RGB/VGA y streams HDMI/DP lógicos. `OUTPUT_720P=0` selecciona VGA 640×480 (25,175 MHz), 1 selecciona 720p (74,25 MHz). La memoria, puente PCIe, DAC/PHY, reloj y pines de otra placa se suministran externamente. El driver de JPEG no es un controlador PCIe. El test `tb_novagpu_unified` y `tb_vga` no sustituyen la prueba física de lane.

MMIO (bytes, palabras de 32 bits): 0x000 ID NVG1, 0x004 versión 0x00010000, 0x008 status, 0x00C comando (0 BEGIN, 1 TRIANGLE, 2 END, 3 SCAN, 4 TEXEL, 5 RT_CLEAR, 6 RT_LOAD, 7 RT_RAY), 0x010/014 contador submitted/accepted, 0x018 flags/clear IRQ, 0x040 port/MPE, 0x044 NEON/cull/shadow, 0x048 texel U/V/RGB565, 0x050–060 resultado TTU, 0x070–080 frames/fragmentos/writes/MPE/underflow, 0x100–17C matriz/XYZ/UV/color, 0x200–220 registros de rayo. Fuente normativa para el mapa de bits: `nova_v1_host_control.v`. No se implementa DMA en RC1.

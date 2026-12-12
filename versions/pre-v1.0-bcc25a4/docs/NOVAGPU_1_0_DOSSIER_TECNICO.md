# NovaGPU TS1T 1.0 — dossier técnico de arquitectura, evidencia y evolución

**Fecha:** 11 de diciembre de 2026. **Nombre del proyecto público:** NovaGPU TS1T 1.0. **Estado:** demostrador experimental FPGA con etapa 16 ensayada por el desarrollador y etapa 17 planificada. No es una tarjeta gráfica comercial ni una especificación de soporte OpenGL/DirectX.

> **Procedencia y revisión.** El material técnico más reciente proviene de un ZIP de la etapa 16 enviado por el desarrollador, una reparación posterior de dos archivos RTL y ocho informes TimeQuest de su compilación en Windows. El árbol Beta 2 de 9/12/2026 está conservado en `versions/beta2_snapshot_2026-12-09/`. Las fuentes de etapa 16 se han sincronizado a `main`; **los reportes temporales sólo se pueden asociar definitivamente con este commit después de verificar la identidad del bitstream y los hashes de la compilación**, y no deben atribuirse al respaldo Beta 2. Los informes nuevos son evidencia aportada por el propietario, no una ejecución independiente en el entorno de GitHub. Este dossier no declara que la etapa 17 se haya ejecutado.

## 1. Hardware y reloj

- FPGA: Intel Cyclone 10 LP **10CL120ZF484I8G** del laboratorio remoto H-BRS FPGA Vision C10.
- Software de compilación: Intel Quartus Prime Lite **24.1std**.
- Proyecto de la etapa 16: **lab/lane.qpf**, top **lane**; placa y pines definidos exclusivamente en **lab/lane.qsf**. No extrapolar las asignaciones eléctricas a otra placa.
- Reloj base **input_clk**: período **13,468 ns**, frecuencia nominal **74,25 MHz**. **output_clk**: generado 1:1, también **74,25 MHz**. Señales de interfaz: RGB y DE, HS, VS de la entrada/salida paralela del laboratorio. No es un transmisor HDMI autónomo.
- Resolución de cálculo **640×480**, relación **4:3**. Imagen **960×720** por escala 3:2, centrada (x 160..1119) en la ventana de vídeo **1280×720**.
- Dos bancos de almacenamiento de imagen de **640×480×4 bits RGB211**: mínimo útil **2.457.600 bits**; el Z16 es interno de tiles, no se almacena en ese formato compacto.
- El sistema puede repetir un framebuffer en cada VS hasta terminar la siguiente pose; la cadencia de salida 60 Hz no demuestra 60 cuadros nuevos por segundo.

## 2. Datos de escena y secuenciación

La ROM **pose.hex** aporta **256 registros de 896 bits**. **pose[511:0]** contiene una matriz de transformación/proyección MVP 4×4 en 16 valores FP32; **pose[895:512]** empaqueta ocho vértices de colisión en mundo, 3 coordenadas signed16 cada uno. La ROM evita computar trigonometría por cuadro. No contiene fotogramas terminados. Las caras del cubo son **12 triángulos** (dos por cada una de seis caras); el suelo usa **dos triángulos** adicionales.

La FSM de **lane.v** avanza por preparación de pose, limpieza y carga de TTU/BVH, selección de 128 coordenadas de rayos, búsqueda de sombras, tratamiento MVU de la máscara, emparejamiento de material, MVP y render por triángulos, terminación de cuadro y presentación. Sus interacciones con TTU, TMU, Nexus/MPE y render dependen del protocolo **valid/ready**. Un enable alto no certifica tráfico útil. Las etiquetas de cara deben conservarse hasta la aceptación y su respuesta; los metadatos de escritura se desplazan con cada píxel.

## 3. Ruta de datos, desde geometría hasta RGB

**ROM de poses → (a) escena de TTU y sombra; (b) materiales y triángulos → TMU de etiquetas → Shader Cluster → MVP FP32 → clipping homogéneo → proyección con división → clasificación de tiles → rasterización de bordes y UV → lectura de texel → prueba Z16 → sombreado → NEON SIMD128 → color RGB565 → PVA → cuantización RGB211 → framebuffer doble → escala y temporización de vídeo.**

El suelo recibe las sombras obtenidas por la ruta (a) antes de la cuantización a 4 bits. El contenido de textura de referencia es blanco, de modo que la existencia del interpolador UV no significa demostrar todavía materiales texturizados arbitrarios. El binner emplea tiles de **16×16**; los vértices fuera de pantalla se tratan mediante clipping homogéneo; los triángulos de canto pueden terminar siendo degenerados y descartarse.

El escritor local conserva juntos **write-enable, posición, banco, color y latencia** en etapas registradas. El intercambio de banco frontal sólo debe ocurrir en VS, al haberse terminado el render y drenado las escrituras. Esta intención está visible en la lógica RTL; la ausencia absoluta de carreras bajo todos los stalls requiere pruebas específicas.

## 4. Inventario de tecnologías realmente integrado / no integrado

| Tecnología | Papel observable del RTL de etapa 16 | Qué no implica |
|---|---|---|
| **NEON, 128 celdas SIMD** | Agrupación de trabajo en 128 lanes y procesamiento RGB565, con sesgos neutros en la escena de cubo. Ruta de color conectada al render. | No prueba 128 píxeles finales/ciclo sostenidos, ISA general, ventajas por vatio ni soporte CUDA. |
| **TTU (Triangle Tracing Unit)** | Se cargan **12 triángulos**, se consultan **128 rayos** del suelo con dirección **(1,3,-1)**, se devuelve intersección y se conserva el hit más cercano. | No es path tracing, rebotes ni 128 unidades ray-tracing simultáneas. |
| **Filtro espacial BVH especializado** | Dos hojas de seis triángulos, límites signed17 de **X+Z**; un rayo de dirección (1,3,-1) mantiene X+Z, permitiendo descartar candidatos sólo cuando ambas hojas lo excluyen. | No es un BVH de recorrido general para rayos de cualquier dirección. |
| **TMU por etiquetas (Token Matching Unit)** | Empareja tokens de geometría y material por índice de triángulo, espera su par antes de alimentar MVP. | No equivale a scheduler completo de hilos ni a driver GPU. |
| **Shader Cluster** | Opcode de semisuma con operandos de material, salida de canales adaptada para la demo. | No demuestra shaders GLSL programables ni ejecución libre de instrucciones FP32. |
| **MPE (prefetch)** | Detecta patrones de lectura de orígenes de rayos en **coordinates.hex**, anticipando potencialmente el siguiente acceso. | El MPE alternativo de lectura de vídeo está conectado a una interfaz no solicitada por el top; enable=1 no implica uso. |
| **Nexus (caché)** | Caché de lectura de **16 líneas** entre MPE y ROM de coordenadas, con respuesta a demanda. | No acredita una red global de VRAM multicliente. |
| **GIA** | Predicción sobre observación de un vértice; la confianza puede adelantar medio bloque en el orden de rayos, conservando índice de destino. | No hay prueba de culling predictivo general ni frames generados. |
| **AFA** | Offset procedural del origen X de los rayos del suelo por pose; la malla del cubo no se altera por este mecanismo. | No acredita agua, vegetación ni animación/deformación universal. |
| **PVA** | Corrección de color RGB565 por tabla antes de RGB211, instalada en la tubería local de escritura. | No acredita antialiasing, kernels programables ni DOF. |
| **MVU** | Interpola **cobertura de máscara de sombras** entre máscara anterior y nueva, con motion vector nulo y tramado espacial. | No genera fotogramas completos; no aumenta FPS de poses distintas. |
| **Controlador de presupuesto** | Examina actividad TTU durante ventanas de ciclos y puede diferir un rayo si se supera ocupación admitida. | No es un aumento demostrado de FPS. |
| **MVP / FP32** | Aplica matriz 4×4 a geometría, cálculo FP32 compartido. | No significa soporte completo IEEE en todas las instrucciones o ISA gráfica general. |
| **Clipping** | Recorta contra volumen homogéneo y emite triángulos tras dividir polígonos. | Se requiere oracle/RTL para probar todos los casos degenerados. |
| **Proyección/divisor** | Conecta clip-space a coordenadas del viewport mediante etapas de división. | Su throughput no se infiere por la frecuencia del reloj. |
| **Binner** | Agrupa triángulos en tiles 16×16 antes de rasterización. | Su ganancia debe medirse frente al control. |
| **Rasterización / UV** | Funciones de borde, interpolación baricéntrica U/V y recíproco; profundidad por tile. | Hay limitaciones de materiales y posibles márgenes STA estrechos. |
| **Texturas** | Se suministra texel blanco **RGB565=0xFFFF** para la prueba de cubo. | No acredita cargar PNG/texturas complejas en tiempo real. |
| **Z buffer** | Compara valores de profundidad Z16 por fragmento dentro de los tiles. | La anomalía celeste no se puede atribuir a Z sin diagnóstico. |
| **Framebuffer/video** | Dos bancos RGB211 de 307.200 muestras, lectura sincronizada con VS, presentación 960×720 centrada. | El video web no mide FPS únicos ni valida salida HDMI. |
| **Host AXI4-Lite / FIFO de vídeo** | Hay módulos históricos disponibles, pero el top autónomo lane no demuestra su utilización general. | No hay host/driver estándar probado. |
| **PCIe, VRAM externa, API OpenGL, Tiny RPG** | Metas de investigación o material histórico. | **No implementados ni validados** por el demostrador presentado. |

Los **128 rayos × 12 triángulos = 1.536** son un máximo de parejas sometidas a prueba por pose *antes* de descartar candidatos. La máscara de sombras cubre una zona del suelo en la imagen interna, aproximadamente **x=192..447, y=256..383**, con celda de 16×16, no sombreado de todo el mundo. Las estadísticas de reducción de trabajo exigirían medición de consultas despachadas/omitidas.

## 5. Reparación de timing de etapa 16: cambio trazable

**Fuente de referencia recibida:** ZIP de etapa 16 con archivos Quartus, primer cuadro y SOF anterior. Ese SOF no era el de la revisión reparada. Según los informes de referencia, setup Slow 100 °C **−9,894 ns**, TNS **−2.781,218 ns** y **0** rutas sin restricciones; la simulación inicial necesitó **2.515.959 ciclos**, escribió **307.200 píxeles** y produjo máscara **00001ffc1fff1fff1fff1fff07ff0000**.

**Cambios RTL preparados para la reparación:** en **lab/lane.v** se registraron la selección de vértices por pose, el triángulo con su etiqueta y los extremos min/max de sombra; en **rtl/cube_shadow_bvh.v** se habilitó entrada de límites precalculados de forma optativa para ese top. El objetivo fue cortar la ruta larga **pose ROM → selector de vértices → X+Z → límites BVH**, sin tocar el período del SDC, los pines del QSF o hacer rutas falsas. Se incorporaron ciclos adicionales de preparación por triángulo. Un modelo Python de referencia y modelo reparado coincidió en **256 poses, 3.072 triángulos y 32.768 consultas de filtro** (equivalencia algorítmica, NO simulación RTL completa).

**Nueva compilación Windows y TimeQuest aportados por el desarrollador:**

| Tipo | Peor slack (ns) | Rutas violadas en muestra |
|---|---:|---:|
| Setup, multi-corner, 150 rutas | **+0,340** | 0 |
| Hold, multi-corner, 50 rutas | **+0,212** | 0 |
| Recovery, multi-corner, 30 rutas | **+6,447** | 0 |
| Removal, multi-corner, 30 rutas | **+3,830** | 0 |
| Ancho de pulso, Slow 100 °C, 30 rutas | **+6,115** | 0 |

El fichero de rutas sin restricciones muestra **0** relojes, entradas y salidas sin restringir, en setup y hold. El camino más exigente de setup se trasladó a **ROM poses → gia_predictor scores**, seguido por rutas del interpolador UV. **Los reportes son de la compilación del desarrollador; falta corroborar el bitstream correspondiente para trazar inequívocamente las cifras al commit.** El reporte de pulso identifica explícitamente Slow 100 °C; no extender este resultado de pulso a esquinas ausentes. El margen mínimo de setup es positivo pero pequeño; un cambio de contenido ROM exige nueva evaluación.

## 6. ¿Cuántos FPS reales?

Frecuencia **74.250.000 ciclos/s**. Para alcanzar **60 poses nuevas/s**, cada una tendría que completarse en **1.237.500 ciclos** en promedio sostenido, sin pérdida en los intercambios. El primer cuadro de referencia, **2.515.959 ciclos**, supera ese presupuesto. La división **74.250.000 / 2.515.959 ≈ 29,51** es un cálculo hipotético si todas las poses costaran igual, no una medición de rendimiento de la etapa reparada ni un dato de FPS físicos. El SOF de referencia y el vídeo web muestran un cubo que cambia orientación, pero sus imágenes pueden repetirse entre VS. Registrar por separado render completo, presentación nueva, repetición e interpolación de sombra.

## 7. Estado visual

En el vídeo compartido se observa una superficie celeste prominente y un cubo parcialmente tapado. **El ángulo/encuadre es una hipótesis razonable**, pero no hay comparación que descarte una anomalía en el orden de triángulos, la profundidad Z, el clipping o la proyección. No decir que el ángulo es el único fallo verificado; las limitaciones de FPS, materiales y validación integral siguen documentadas.

## 8. Las 17 etapas: registro sin atribuciones inventadas

Los repositorios contienen hitos históricos **0.1–0.9** y **1.0 Alpha/Beta**, con pruebas de placa, triángulos, raster, perspectiva, profundidad, buffer doble, NEON, servicios de memoria, TTU, sombras, sincronización y trabajos de timing. Los documentos actuales **no permiten mapear sin incertidumbre cada uno de esos hitos a una etapa conversacional 1–14**: se preserva su historia sin inventar resultados exclusivos por número.

- **Etapas 1 a 14:** desarrollo progresivo y validaciones parciales, identificables en archivos históricos, commits y logs, no todas equivalentes a implementación física.
- **Etapa 15:** integración y ampliaciones de ruta de render/tiles y tecnología de soporte; antecedente de etapa 16.
- **Etapa 16:** cubo renderizado a 640×480, escena TTU, doble framebuffer, registros de timing reparados; evidencia TimeQuest positiva compartida por el usuario.
- **Etapa 17 — SÓLO PLAN:** pulido de algunos detalles visuales y sustitución de **pose.hex** para mejorar el ángulo/encuadre del cubo. **NO** se programará control de cámara por interruptores. **NO** se afirma que esta etapa se haya ejecutado o verificado.

## 9. Plan y límites de la etapa 17

Los cambios previstos son exclusivamente **ajustes menores visuales y una revisión coherente de pose.hex**. Se conservarán 256 poses, 896 bits/entrada y la correspondencia entre la matriz MVP y los vértices de mundo para TTU. El propósito es buscar un encuadre que muestre mejor el cubo sin alterar la escala 4:3 ni el contrato de vídeo. El procedimiento de comprobación propuesto será comparar varias poses, bordes de pantalla, caras de canto, máscaras TTU, dos intercambios de banco, sincronización de vídeo y reportes STA posajuste.

**No hay implementación ni medidas de etapa 17**. Como pose.hex inicializa ROM física en el SOF, para que la FPGA remota use valores nuevos se debe **recompilar el proyecto y reprogramar un SOF nuevo**, aunque no se cambie ninguna línea de RTL; no existe ajuste dinámico de cámara mediante interruptores en esta propuesta.

## 10. Requisitos de reproducción y pendientes

Verificar que el commit de código usado, el SOF y los informes pertenecen al **mismo ajuste** mediante SHA-256. Conservar QSF/SDC originales, toolchain, entradas y protocolo. Faltan comparación RTL de varias poses; pruebas con stalls y respuestas consecutivas, 307.200 escrituras sin pérdidas/duplicados, banco frontal estable y varios VS; investigación visual antes/después; FPS de cuadros realmente nuevos; y comprobación del resto de modelos de pulso. No atribuir la finalización de esos requisitos a la simple existencia de un módulo o a un Flow Successful.

**Licencia:** revisar LICENSE; repositorio visible no equivale automáticamente a licencia open-source. La finalidad sigue siendo investigación y demostración, no producto comercial validado.

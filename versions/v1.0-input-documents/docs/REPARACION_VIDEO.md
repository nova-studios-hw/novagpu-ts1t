# Revisión RC1: diagnóstico, decisión y corrección

## 1. Datos que motivaron el cambio

Base exacta: etapa 19, `lane.sof` SHA-256 `755c660b2f2509feb5106658ee51c1271636a0fa5c87640033f50ef0d019d26e`; 86.562 LE, 360 M9K, peor setup +0,562 ns y peor hold +0,190 ns, TNS cero. El usuario observó franjas, suelo dividido y movimiento del encuadre con ROM y JPG. La revisión intermedia impuso una condición de bloqueo por período de VS y DE exactos, y produjo una regresión negra confirmada en captura. Se abandona esa revisión por completo. La captura negra no permite distinguir por sí sola un bloqueo del scanout, ausencia de banco frontal o fallo del renderizador. La causa física exacta del bloqueo sigue sin medirse. Se conservan los archivos históricos en `referencia/etapa19`.

La FAQ oficial de FPGA Vision confirma reloj 74,25 MHz, entrada/salida 1280×720 a 60 Hz, repetición de imagen estática y captura JPEG: https://www.h-brs.de/en/node/78781 ; versión extensa: https://www.h-brs.de/de/emt/frequently-asked-questions-fpga-vision-remote-lab . La FAQ no proporciona una traza eléctrica de la placa CX1 ni garantiza que nunca haya transiciones anómalas. La nueva salida usa temporización nominal CEA 720p positiva, también presente en el top portable original; falta comprobar que el frame grabber particular la adquiere correctamente.

## 2. Revisión funcional (antes de editar)

- Original: `x` avanzaba mientras DE, se reiniciaba cuando DE=0. `y`, `row_base` y `vphase` avanzaban al terminar cada línea DE. Un flanco positivo de VS reiniciaba vertical y podía publicar el framebuffer si estaba PRESENT. Por tanto, la temporización de entrada controlaba directamente la dirección de salida y el banco visible. En el modelo anterior, omitir la línea 200 desplazó la primera lectura posterior a (160,201); un pulso VS espurio en blank horizontal permitía un cambio de banco a mitad de cuadro. Esas reproducciones son vulnerabilidades, no mediciones de la entrada real. Con entrada 720p ideal no se reproducía el defecto. Se adjunta la imagen del modelo previo, etiquetada como histórica.
- La revisión intermedia bloqueó RGB y swap al no validar exactamente la señal. La salida negra del usuario invalida esa estrategia. No se vuelve a exigir ningún lock de entrada para que la GPU dibuje o publique.
- Se revisó la ruta writer `we0/we1/we2`, M9K, paleta y HUD; el modelo no encontró un desfase de latencia en la ruta nominal original. Se conserva la ruta de escritura, el DRAIN de raster, la inferencia RAM y la latencia RGB/sync.
- El oráculo geométrico FP64 del paquete A produce 58.880 píxeles de suelo y cero huecos en la diagonal; interior erosionado 54.524 píxeles. Esto descarta una separación topológica del quad de entrada, **no** errores del raster/Z de HDL. Sigue abierta la causa física del suelo partido. El tramado de sombra 4×4 está limitado a la zona del receptor; no equivale a las franjas superiores.
- AFA: en la base se lanzaba en POSE con `angle`, aunque un paquete externo fijo proporcionaba su propia pose. El índice LUT era `angle ^ phase`, y su delta con desplazamiento aritmético podía variar entre -1 y 0. Por código, esta ruta podía cambiar la sombra, no trasladar toda la escena. Se fija su muestra para host; no se deshabilita AFA ni MVU y no se congela ROM.

## 3. Diseño RC1

**Único archivo RTL modificado: `lab/lane.v`.** Se verifica la identidad de los 51 archivos originales restantes del proyecto/driver/RTL.

### Salida autónoma

Separación de coordenadas: `x/y` son las de recepción NGP1; `scan_x/scan_y` pertenecen solo a salida. Cada línea: 1.280 activos, 110 front porch, HS alto 40, 220 back porch = 1.650. Cada cuadro: 720 activos, 5 front porch, VS alto 5 líneas (8.250 clocks), 20 back porch = 750. Total 1.237.500 ciclos, 60 Hz nominal. `clk_o=clk`, no PLL ni reloj añadido. El reset comienza en y=720,x=0 (blank). Los pines arrancan en blanco y la primera región activa es completa. Mientras no haya imagen publicada, RGB negro. La pérdida de DE/HS/VS no altera la salida si se conserva `clk`.

Barras y escalado: dentro de x=160..1119 el contador horizontal sigue 0,0,1,2,2,3, etc. Vertical sigue la misma pauta; solo avanza al finalizar líneas activas hasta 718, se mantiene en 479 hasta el fin de trama, se reinicia al pasar y=749→0. Outside_image restablece col/hphase. Se publica en x=0,y=720 exclusivamente si PRESENT y `!we0&&!we1&&!we2&&!tile_write`. Si el dibujo no terminó, se repite el cuadro completo anterior. El cambio de banco en blank no afecta muestras visibles en el pipeline. El HUD usa las coordenadas de salida y las publicaciones reales por 60 fronteras de salida; no depende de VS de entrada.

### Entrada y host

Se preserva el receptor NGP1 byte por byte. El top limita x a 1280/y a 720. Un intervalo DE inactivo de 4096 clocks reacquiere origen antes de la próxima región activa; un flanco VS en blanco cuando y=0 o >=720 también es válido. Un hueco de una línea no alcanza ese umbral (2020 clocks entre finales/inicios de activos). Tras interrupción se recupera el receptor con el siguiente paquete íntegro; CRC impide activar geometría incompleta (no es un mecanismo criptográfico). Este criterio presupone una entrada con blank vertical de varias líneas; no se afirma haber medido la señal real. La salida nunca queda bloqueada por la adquisición de entrada.

AFA se lanza en HOST_MATRIX, cuando el nuevo banco NGP1 ya está activo. Para ROM conserva LUT con `angle` y temporizador original (una solicitud por pose). Para host, fase reset y LUT index 0; la muestra fija produce offset 0. La geometría y UV no se modifican. El resultado de sombra/ciclos puede diferir de los valores históricos; no se rellenan cifras nuevas sin simulación HDL.

### Diagnóstico físico

SW0/`enable_in(0)` sincronizado en dos FF y latched en blank. OFF = GPU, ON = patrón RGB de `scan_x[8]^scan_y[8],scan_x[7],scan_y[7]` con sincronismos idénticos, no requiere que render complete. El switch no se usa para forzar éxito ni deshabilita el render. Sirve para separar captura/temporización de un error de framebuffer/render. SW1/SW2 no tienen asignación nueva.

### Paleta y damero

El framebuffer original tiene 4 bits. El material, modulación, gamma y cuantización pueden colapsar las dos intensidades de damero a un mismo código. Un cálculo de la ruta de color (sin sombra ni rasterización) da índices 12/12, 1/3, 14/14, 1/6, 15/15, 4/4 para las seis caras. No es una captura. El paquete sí incluye las dos intensidades. El suelo reutiliza UV constante de la aplicación de referencia. No se amplía la RAM ni se altera el JPG: la prueba visual debe priorizar estabilidad y escena A/B distinta, y la prueba HDL debe comprobar UV/texeles reales. Una mejora futura de precisión de color exige medir recursos y rendimiento.

## 4. Revisión de timing, anchuras y RAM

- `scan_x` 11 bits (0..1649), `scan_y` 10 bits (0..749), `input_blank` 13 bits (0..4096); x/y saturan sin wrap. col 10 bits, fases 2 bits, row_base 19 bits (máximo 306560); dirección 20 bits (máximo 614399). No div/mult nuevos en scanout, solo incremento, comparadores, suma de 640 y fase. No existe un contador de periodo exacto de 21 bits alimentando un bloqueo global.
- Se conserva la RAM 614400×4 y su lectura/escritura síncrona sin reset de datos. Los caminos de escritura/paleta y render DRAIN permanecen idénticos; la comparación `tile_write` adicional asegura que no nace una escritura en el swap. No se cambia el número de memorias. El nuevo control agrega 21 bits de scan, 13 de blank y 11 de diagnóstico (45 bits explícitos), además de lógica combinacional y cambios de fanout; no es una estimación post-Fit.
- Por RTL, a E0 se muestrea `display_addr` y los controles; E1 captura `display_pixel_q`/controles d; E2 registra RGB/DE/HS/VS. HUD y patrón diagnóstico viajan por los mismos registros. La prueba de pines comprueba por separado período y ancho, todas las coordenadas y bancos alternos. El cambio de banco se produce después del final de DE, con margen de blanking.
- `lane.sdc`, `lane.qsf`, pinout, período 13,468 ns, clock generado, IO delays y demás restricciones son idénticos. No se añaden false paths/multicycle ni se relaja timing. STA anterior no garantiza que el Fitter conserve ubicación/retardo en RC1; se requieren todos los modelos.
- Se comprobó léxicamente que no hay nuevos literales basados adyacentes a `?` (causa del error de síntesis de la revisión intermedia), se verificaron delimitadores, begin/end y hashes. No equivale a compilación Verilog. Quartus e Icarus no estaban instalados y el intento de obtener el paquete Icarus vía Debian falló por red. Las pruebas HDL se entregan sin marcar ejecutadas.

## 5. Evidencias y asuntos abiertos

`resultados/diagnostico_modelo/rc_fb_1.png` y `rc_pins_2.png` son el mismo patrón A en framebuffer/pines **modelados**; `rc_fb_2.png`/`rc_pins_3.png` patrón B. `rc_pins_4.png` vuelve a A. 52 cuadros modelados, 47.923.200 píxeles incluidos cuadros de arranque negro, sin discrepancia. Primer píxel incorrecto de RC1 en ese modelo: ninguno. Los oráculos geométricos son colores de identificación de superficies, no render real. Las capturas del framebuffer/pines HDL se generarán con las pruebas incluidas y se compararán sin asumir que el modelo prueba el hardware.

Causas físicas aún abiertas: si existían errores en DE/VS o en la captura, por qué la revisión intermedia quedó negra exactamente, si el raster/Z genera un suelo continuo en RTL, si el patrón de damero es visible en las caras, y si la placa adquiere la salida autónoma positiva. La reparación elimina por construcción la dependencia de la salida de DE/VS y estabiliza el AFA del host. No se afirma haber reparado físicamente todo hasta pasar las pruebas de release.

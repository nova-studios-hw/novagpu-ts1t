# Verificación, construcción y liberación 1.0

## Resultados de la revisión RC1 (ejecutados)

| Comprobación | Evidencia real | Estado |
|---|---|---|
| Identidad del proyecto y base | `audit.log`, `review.log`, `source_hashes.json`, `lane_original.v` | PASS: 51 archivos originales intactos, writer y máquina de render intactos, restricciones y memoria sin cambios. |
| Driver y protocolo | `driver.log` | PASS GCC: errores/pila/límites; C regeneró el paquete original byte por byte. JPG original y escena B contienen exactamente los 12.288 bits; CRC de A/B válido y alteración rechazada por oráculo. |
| Patrón diagnóstico | `patterns.log`, `pattern_0/1.hex` | PASS: 16 códigos representables, esquinas/filas/suelo y marcas diferenciadas. |
| Modelo de salida | `video_model.log` y PNG | PASS: 4 fases reset, 13 cuadros cada una, 47.923.200 píxeles, tres swaps por corrida, HS40/VS8250, DE1280, periodo exacto. Fuente invertida, sin sincronismo, pérdida de línea, interrupción y recuperación. |
| Oráculo geométrico | `geometry.log` | PASS: suelo 58.880, sin huecos, 54.524 interiores para comprobar RTL; 39.028 etiquetas distintas A/B. |
| Conversor JPEG | `jpeg.log` | PASS: JPEG 1280×720 A y B decodificados y comprobados. |
| HDL, Quartus, prueba física | No hay ejecución nueva disponible en este entorno. | PENDIENTE. |

Los modelos son implementaciones de software, no ejecución de RTL. Ninguno demuestra que el raster de hardware produzca exactamente sus imágenes. La carpeta `referencia/etapa19` contiene resultados históricos solamente. El directorio `lab/output_files` se crea en una compilación nueva.

## Pruebas HDL incluidas (no ejecutadas en RC1)

| Suite | Objetivo |
|---|---|
| `tb_scene` | CRC/bancos/registro de escena. |
| `tb_tmu` | Matching, colisiones y contrapresión. |
| `tb_filter` | 32.768 decisiones de cobertura. |
| `tb_gia` | Predicción/confianza y límites. |
| `tb_vga`, `tb_novagpu_unified` | Top portable: AXI/MMIO, comandos, TTU, render, memoria y vídeo. |
| `tb_reference` | Dos poses ROM (0,64), cobertura única 307.200, vaciado, hash y ciclos. |
| `tb_host_ingress`, `tb_host_frame` | Paquete a registros/TTU/textura/triángulos y cuadro completo; se conserva la referencia de métricas. |
| `tb_lane_video_rc` | Aísla productor, usa writer/PVA/RAM/scanout reales; reconstruye framebuffer y RGB desde pines; A,B,A, dirección, límites, barras, sin mezcla, pérdida de entrada, reset/VS invertido y SW0. |
| `tb_lane_scenes` | Render no forzado, JPG A repetido 7 cuadros, CRC alterado, B, comparación RGB/Z estática, continuidad del suelo interior, pines; modo +ROM verifica pose y encuadre. |

Las pruebas de vídeo usan reloj de 13,468 ns. La prueba del núcleo original `tb_reference` usa un reloj simulado abstracto y cuenta ciclos; no sirve para medir STA. Cada suite debe terminar con PASS, no solo compilar. Las imágenes PPM pueden abrirse o convertir a PNG con `tests/convert_images.py`. Una discrepancia debe informar el primer pixel incorrecto o fase; no se corrige el oracle para hacer pasar el RTL.

## Comandos reproducibles

Desde la raíz:

- Linux, software: `bash tests/run_models.sh` (Python 3 con numpy/Pillow, gcc/g++, estándar C++17). En Windows se pueden ejecutar los comandos individuales del script con GCC, o usar WSL. El conversor JPEG solo requiere Pillow.
- Windows HDL: `powershell -ExecutionPolicy Bypass -File tests/regression.ps1`; Linux HDL: `bash tests/regression.sh`. Requiere Icarus `iverilog` y `vvp` en PATH. Guarda `resultados/*.log` y `resultados/diagnostico_hdl/`.
- Compilación Quartus Lite 24.1 con Cyclone 10 LP: en `lab` ejecutar `quartus_sh --flow compile lane` y `quartus_sta lane -c lane`. Revisar mensajes de síntesis y Fitter, y `output_files/lane.sta.rpt` / `.sta.summary`, `.fit.rpt` y `.map.rpt`.
- Regresar a raíz: `python tests/validar_entrega.py`. Verifica frescura, hash no histórico, recursos, inferencia de framebuffer, todos los grupos de timing, ausencia de clocks/ports/paths sin restricciones en el informe, logs y métricas. No marca validación física: eso se registra aparte.

## Referencia de rendimiento y tolerancias

| Magnitud | Etapa 19 histórica | RC1 |
|---|---:|---|
| LE | 86.562 /119.088 | Pendiente Fitter |
| M9K | 360 /432 (300 framebuffer) | Pendiente Fitter |
| Bits de RAM | 2.779.072 /3.981.312 | Pendiente Fitter |
| Multiplicadores 9-bit | 212/576 | Pendiente Fitter |
| Setup mínimo | +0,562 ns | Pendiente STA |
| Hold mínimo | +0,190 ns | Pendiente STA |
| TNS | 0 | Pendiente STA |
| ROM pose 0 | 980.702 ciclos, hash 41e48dba | Pendiente HDL |
| ROM pose 64 | 846.317 ciclos, hash 0ffbb8a4 | Pendiente HDL |
| Host A | 916.069 ciclos | Pendiente HDL |
| Host A triángulos / TTU / texeles | 14 / 12 / 256 | Debe conservar |
| Escrituras | 307.200 | Debe conservar, únicas |
| Píxeles no borrado | 85.144 | Pendiente HDL; investigar cualquier cambio |
| Fragmentos receptor en sombra antes de Z | 4.309 | Pendiente HDL; AFA determinista puede cambiar este conteo |

Se requiere revisar cualquier cambio de métricas, especialmente AFA. Un cambio explicado de ciclos/sombra se acepta solo con evidencia y decisión explícita del mantenedor; `validar_entrega.py` detiene aprobación si hay diferencias hasta que se documenten en `resultados/ACEPTACION_METRICAS.md` con referencias a pruebas nuevas. No se acepta superar 1.237.500 ciclos en los casos de referencia si se afirma 60 nuevos cuadros/s. Un valor de FPS del HUD no demuestra por sí solo que el host activó el paquete, que las sombras sean correctas o que la imagen esté estable.

## Criterio físico y acta final

En C10 normal (CX1), cargar SOF nuevo; todos los switches OFF. Seleccionar entrada habitual, capturar ROM en instantes diferentes: pose avanza, barras/suelo/encuadre fijos. Subir el JPG original; actualizar la imagen varias veces y guardar al menos tres JPEG de salida a resolución completa. Registrar hash de SOF, placa, estado switches, nombres de entrada y capturas. Cargar B sin recompilar; debe distinguirse claramente. Si se desea probar rechazo CRC en hardware, el archivo `tests/scene_bad.hex` contiene bits alterados; su codificación JPEG para prueba deliberada debe conservar el CRC inválido (el conversor normal se niega a producirlo). Pruebas HDL ya contemplan esa alteración. No usar paquetes inválidos como flujo normal.

Prueba de diagnóstico si hay negro: SW0 ON → patrón RGB estable; OFF → GPU. Si ambos negros, verificar SOF, señal/clock/sync y captura; si solo GPU negra, revisar fallo de secuenciador/estado de framebuffer. Si hay patrón estable pero el suelo partido persiste, comparar capturas HDL de framebuffer y salida para localizar si está antes de scanout. No se declara ninguna causa cerrada sin su evidencia correspondiente.

El cierre de 1.0 exige: HDL PASS, Fitter dentro de dispositivo, M9K inferidas, todos los modelos de STA con setup/hold positivos y TNS cero, sin excepciones nuevas ni rutas no restringidas, ROM activa, A estable, B distinto con el mismo SOF, captura física válida. Registrar nuevo SHA256 del SOF. Entonces el mantenedor puede pasar de RC1 a release 1.0 sin ocultar límites del perfil.

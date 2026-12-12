# NovaGPU TS1T 1.0 — candidata a entrega final (RC1)

**Estado:** fuentes completas de la GPU para Cyclone 10 LP, con reparación de vídeo independiente de la entrada. **No calificada aún**: no se ejecutó Icarus ni Quartus en el entorno de preparación, y falta la prueba física. No hay SOF nuevo en el ZIP. No programar el SOF histórico como si fuera la corrección.

## Arranque rápido (Windows)

1. Extraer en una carpeta nueva. El proyecto es `lab/lane.qpf`, top `lane`, FPGA `10CL120ZF484I8G`. No copiar DB ni `output_files` de otras versiones.
2. Si tienes Icarus Verilog, ejecutar `powershell -ExecutionPolicy Bypass -File tests/regression.ps1` desde la raíz. El flujo genera registros de simulación nuevos y capturas PPM en `resultados/diagnostico_hdl`. Si un test falla, guardar el registro; no declarar la versión final.
3. Abrir `lab/lane.qpf` en Quartus Prime Lite 24.1 y ejecutar **Processing > Start Compilation**. Alternativa en una terminal con Quartus en PATH:

   ```powershell
   cd lab
   quartus_sh --flow compile lane
   quartus_sta lane -c lane
   Get-FileHash output_files/lane.sof -Algorithm SHA256
   cd ..
   python tests/validar_entrega.py
   ```

   El validador exige pruebas HDL recientes, informes nuevos, márgenes positivos y TNS cero. No exige un hash inventado para la versión nueva. Si el validador señala diferencias de métricas, investigar antes de aprobar. No usar el SOF de `referencia/`.
4. Cargar `lab/output_files/lane.sof` en **C10 normal**, CX1. Dejar los tres switches OFF. Con una entrada normal debe girar la escena de arranque; después subir `driver/cubo.jpg`. Pulsar «Actualizar imagen de salida» varias veces, abrir las capturas a resolución completa. El cubo del JPG debe quedar en 24°, el suelo continuo, el encuadre estable. Sin recompilar subir `resultados/escena_b.jpg`; la geometría y el material deben cambiar. Para retornar a ROM, reprogramar/restablecer con una imagen normal, no con el JPG todavía activo.
5. Si sigue negra, activar temporalmente `enable_in(0)`. Debe aparecer un patrón RGB generado por los contadores de salida, independiente del renderizador/driver. Desactivar para volver a la GPU. Si el patrón no aparece, guardar la captura y los informes: no confundirlo con un fallo de geometría. Si aparece pero la GPU no, revisar `have_image`, estado FAULT y escrituras. Es una herramienta de diagnóstico, no el modo normal ni una sustitución de la GPU.

## Índice del proyecto

| Documento | Contenido |
|---|---|
| [Arquitectura y tecnologías](docs/ARQUITECTURA.md) | Ruta real del hardware, inventario de cada RTL, memoria, alcance y transporte portable. |
| [Driver y protocolo](docs/DRIVER.md) | API C, comandos, formato NGP1, CRC, creación y prueba de JPEG. |
| [Reparación y QA](docs/REPARACION_VIDEO.md) | Regresión negra, propuesta, análisis funcional/timing, evidencia y pendientes. |
| [Verificación y release](docs/VALIDACION.md) | Casos, resultados reales, instrucciones, criterio de cierre físico y STA. |
| `referencia/etapa19/` | SOF y reportes históricos, código top original, hashes de fuentes. |
| `resultados/` | Resultados nuevos de software y modelo; estímulos A/B. No son informes de Quartus de esta revisión. |
| `tests/` | Pruebas de C, oráculos, modelo C++, benches HDL y automatización de compilación/validación. |
| `rtl/`, `lab/`, `driver/` | Fuentes completas, ROM, proyecto y aplicación de ejemplo. |

El perfil 1.0 es un GPU experimental con su propia API C de función fija inspirada en un subconjunto OpenGL 1.1. No es un controlador OpenGL certificado, una tarjeta PCIe, un GPU moderno de escritorio ni una implementación integral de IEEE-754. ROM es una escena de arranque para verificación, no la totalidad del producto; el transporte NGP1 permite cargar otras escenas con el mismo SOF.

Prueba negativa opcional en C10: con A ya activa, subir `resultados/escena_crc_invalido.jpg` (JPEG deliberadamente alterado, CRC incorrecto). Debe mantenerse A; después subir B y comprobar el cambio. La prueba negativa solo está comprobada en software hasta ejecutar HDL/hardware.

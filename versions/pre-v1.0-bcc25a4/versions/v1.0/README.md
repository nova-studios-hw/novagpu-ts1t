# NovaGPU TS1T 1.0 — entrega de etapa 16

La etiqueta de producto es **NovaGPU TS1T 1.0**; la etapa 17 **no** está implementada. El directorio activo es `rtl/` (34 módulos Verilog), `lab/` (top lane, ROM y Quartus) y `verification/` (pruebas de fuente).
El respaldo independiente de Beta 2 reside en `versions/beta2_snapshot_2026-12-09/` y nunca debe confundirse con esta versión.

## Archivos
- `versions/v1.0/etapa16_todo_proyecto.tar.xz`: copia comprimida de **243 archivos** de la entrega de fuentes y reportes, incluidos archivos auxiliares, referencia anterior y logs TimeQuest. SHA-256 **ad85b68ac6d02d80aeab1ce8d352f1750637eb7f81315badd81d37b01a8a0947** (176.488 bytes).
- `versions/v1.0_stage16_sources.tar.xz`: paquete adicional de 48 archivos esenciales de configuración y fuentes. SHA-256 **dd953eef8851f86d50dcbb691dc80dbb222adac8c2627b2b6b6900d789d6f6ba** (60.256 bytes).
- **Archivos activos editables:** `rtl/*.v`, `lab/lane.v`, `lab/pose.hex`, `lab/lane.qpf`, `lab/lane.qsf`, `lab/lane.sdc` y bancos de prueba `verification/`.

## .sof pendiente
El único `lane.sof` que aparece en el ZIP de referencia de esta conversación estaba fechado a las 02:34, anterior a la compilación de timing reparado. El nuevo SOF correspondiente a la ejecución posterior de las ~03:21 **no se encuentra en los archivos recibidos**. Por seguridad y reproducibilidad, **no se ha publicado ningún .sof como bitstream final de NovaGPU TS1T 1.0**. Cuando se proporcione el archivo correcto, compararlo con la compilación (compilador/identidad de proyecto y hora/hashes) y colocarlo en `lab/output_files/lane.sof` con su ficha de procedencia.

## Alcance de evidencias
Los reportes de setup/hold/recovery/removal aportados para esta revisión muestran 0 violaciones reportadas y slack mínimo positivo a 74,25 MHz. El control de cámara por interruptores no forma parte del alcance 1.0 documentado; para la etapa 17 sólo está previsto pulido visual y actualización de `pose.hex`. Cualquier cambio posterior al archivo de ROM requiere nuevo SOF y nueva comprobación STA. Los 60 cuadros únicos por segundo aún no están certificados.

Para reproducir: usar `lab/lane.qpf` con Quartus Prime Lite 24.1std, el dispositivo y pines fijados en QSF, y ejecutar pruebas disponibles antes de generar el SOF. El README histórico del proyecto Beta 2 no sustituye esta fuente.

No olvidar las condiciones de LICENSE y de los archivos de proveedor Intel.

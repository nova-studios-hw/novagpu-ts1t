# NovaGPU TS1T 1.0

**Proyecto experimental de arquitectura gráfica en Verilog, desarrollado a lo largo de 17 etapas planificadas de trabajo.** Las etapas **1–16** abarcan prototipos, integración y reparaciones; **la etapa 17 permanece planificada**: sólo pulido visual y cambio de **pose.hex**. No se ha implementado control de cámara mediante interruptores.

## Estado documentado: 11 de diciembre de 2026

El demostrador más reciente compartido por el desarrollador es **etapa 16**, con cubo animado, 640×480 de render, imagen 4:3 de 960×720 centrada en 1280×720, sombras por TTU y un diseño Cyclone 10 LP que usa **74,25 MHz**. Los reportes TimeQuest aportados para la revisión reparada muestran **setup +0,340 ns**, **hold +0,212 ns**, **recovery +6,447 ns** y **removal +3,830 ns**, sin violaciones en las rutas listadas y **0 rutas sin restricciones**; mínimo ancho de pulso Slow 100 °C **+6,115 ns**. Los datos son reportes entregados por el propietario, **no una compilación ejecutada desde este commit**. El vídeo muestra animación, pero **no certifica 60 FPS reales de cuadros distintos**.

**Fuentes actuales en `main`:** esta revisión incluye el RTL de la **etapa 16** en `rtl/` (34 módulos), el top `lab/lane.v`, `lab/pose.hex`, `lab/lane.qpf`, QSF/SDC y bancos de prueba en `verification/`. **La Beta 2 quedó respaldada íntegramente en `versions/beta2_snapshot_2026-12-09/`**. Los reportes TimeQuest proceden del desarrollador; falta contrastar el `.sof` reparado y los hashes de la misma compilación antes de atribuirlos inequívocamente a un commit. La etapa 17 continúa como PLAN.

## Documentación de 1.0

- **[Dossier técnico: arquitectura, todas las tecnologías, pruebas, límites y evolución](docs/NOVAGPU_1_0_DOSSIER_TECNICO.md)**
- **[Etapa 17: sólo pulido visual y pose.hex (PLAN)](docs/ETAPA17_PLAN.md)**
- **[Material histórico Beta 2](docs/ARCHITECTURE.md)** — no confundir con el diseño de etapa 16.
- **[Registros históricos de verificación](docs/VERIFICATION.md)** — métricas Beta 2, distintas de etapa 16.

## Arquitectura y limitaciones

La ruta de etapa 16 documentada integra una fuente de 256 poses, matriz MVP FP32, clipping, proyección, clasificación por tiles, raster, profundidad Z, TTU de sombras, filtro BVH especializado, emparejamiento TMU por etiquetas, Shader Cluster, acceso a coordenadas vía MPE/Nexus, GIA/AFA, postproceso PVA, interpolación MVU de cobertura y color NEON SIMD128. **La presencia de un módulo no prueba rendimiento ni compatibilidad API**: el dossier separa conexiones activas, bypass e interfaces históricas.

**No se afirma** soporte general OpenGL, PCIe, VRAM externa, Tiny RPG, ni 60 cuadros únicos/s. El primer cuadro de la referencia necesitó 2.515.959 ciclos frente a los 1.237.500 requeridos por cuadro para 60 FPS a 74,25 MHz; son observaciones de simulación y cálculo, no mediciones físicas del FPS de la revisión reparada. La superficie celeste que puede ocultar el cubo se investigará desde el encuadre en la etapa 17, sin haber descartado antes problemas de Z o proyección.

## Reproducibilidad y licencia

La etapa 16 usó **Quartus Prime Lite 24.1std** y **Cyclone 10 LP 10CL120ZF484I8G** en H-BRS FPGA Vision. Las salidas de color, vídeo y pinout dependen del laboratorio y no funcionan directamente como HDMI. Revise los archivos QSF/SDC de la revisión exacta. La licencia disponible en [LICENSE](LICENSE) puede restringir redistribución y uso fuera de evaluación.

Los desarrollos anteriores y el material original están conservados en el historial del repositorio. La asistencia de IA en investigación y RTL se documenta por separado de los resultados de simulación, síntesis, STA y hardware.

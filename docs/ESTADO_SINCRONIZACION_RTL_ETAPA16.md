# Estado de sincronización RTL — 11 diciembre 2026

**Respaldado en GitHub main:** carpeta `versions/beta2_snapshot_2026-12-09/` con el árbol Git exacto anterior a la actualización 1.0. Incluye el código Beta 2 completo, proyecto Quartus, scripts, documentación y licencia del commit de origen.

**Pendiente de importación al main:** la fuente RTL de Etapa 16 validada por el desarrollador no se puede incorporar automáticamente desde el ZIP local en este entorno porque el conector GitHub sólo permite crear blobs desde texto y el runtime del ZIP no tiene acceso de red a GitHub. No afirmar que el HEAD actual contiene la fuente de etapa 16 hasta que se complete un push.

Se preparó un paquete descargable en la conversación: `NovaGPU_TS1T_1_0_ETAPA16_COMPLETA_GITHUB_MAIN.zip` (SHA-256 `20faa0a65c2d067f5dbd7d9eee9df538f82e1ae1d34f4e5c0c87e443e7173df9`). Contiene **34 archivos RTL**, `lab/lane.v`, `lab/lane.qpf`, `lab/lane.qsf`, `lab/lane.sdc`, `lab/pose.hex`, archivos auxiliares, prueba y los ocho reportes TimeQuest aportados. También incluye `PUBLICAR_MAIN_ETAPA16.ps1` que verifica SHA y copia fuentes, evidencia y proyecto a ambos repositorios y realiza push en `main` usando credenciales Git del propietario. El script no crea ni verifica un SOF; sigue siendo imprescindible comprobar equivalencia con el binario que generó los informes.

**Etapa 17:** únicamente pulido visual y actualización de `pose.hex`. Todavía **no implementada**, sin nuevo control por interruptores.

**Licencia:** `LICENSE` se dejó intacto; el respaldo conserva el histórico MIT, que no puede cancelarse retrospectivamente.

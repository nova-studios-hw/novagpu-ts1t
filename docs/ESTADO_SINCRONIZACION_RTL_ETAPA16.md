# Estado de sincronización RTL — 11 diciembre 2026

**Respaldado en GitHub main:** carpeta `versions/beta2_snapshot_2026-12-09/` con el árbol Git exacto anterior a la actualización 1.0. Incluye el código Beta 2 completo, proyecto Quartus, scripts, documentación y licencia del commit de origen.

**Importación completada:** el árbol de fuentes Verilog, ROM, QPF/QSF/SDC, archivos de include y scripts/testbenches de etapa 16 se incorporó a `main` mediante blobs de texto exactos a través del conector GitHub. La carpeta `rtl/` contiene los 34 módulos activos de la etapa 16. El `.sof` de la compilación reparada todavía no está disponible; no confundir con el `.sof` anterior al arreglo.

Se preparó un paquete descargable en la conversación: `NovaGPU_TS1T_1_0_ETAPA16_COMPLETA_GITHUB_MAIN.zip` (SHA-256 `7c4a31cff6d1078c3a978b832903db7763691f22f4de521bb1db64ebd28e649d`). Contiene **34 archivos RTL**, `lab/lane.v`, `lab/lane.qpf`, `lab/lane.qsf`, `lab/lane.sdc`, `lab/pose.hex`, archivos auxiliares, prueba y los ocho reportes TimeQuest aportados. También incluye `PUBLICAR_MAIN_ETAPA16.ps1` que verifica SHA y copia fuentes, evidencia y proyecto a ambos repositorios y realiza push en `main` usando credenciales Git del propietario. El script no crea ni verifica un SOF; sigue siendo imprescindible comprobar equivalencia con el binario que generó los informes.

**Etapa 17:** únicamente pulido visual y actualización de `pose.hex`. Todavía **no implementada**, sin nuevo control por interruptores.

**Licencia:** `LICENSE` se dejó intacto; el respaldo conserva el histórico MIT, que no puede cancelarse retrospectivamente.

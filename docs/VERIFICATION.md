> ARCHIVO HISTÓRICO BETA 2 (9 DE DICIEMBRE DE 2026). Este texto refleja la revisión anterior. Para el avance de NovaGPU TS1T 1.0, la evidencia de la etapa 16 y el plan acotado de la etapa 17, consulte [dossier técnico](NOVAGPU_1_0_DOSSIER_TECNICO.md).

# Verification and evidence ledger — Beta

All figures below come from developer-provided outputs and remote lab
videos captured on 2026-12-09, not tests run by a third-party certifier.

## Digital suite — 22 PASS
Each result is named and recorded in
[the archived owner console log](evidence/beta2_digital_qa_owner.log).
Checks cover one active Quartus revision, board sources and constraints,
TTU topology, real world vertices, non-precomputed 3D ray intersections,
NEON video routing, M9K memory, independent 16-yaw math oracle, HDL TTU
simulations, full 57,600-pixel end-to-end simulation, and Yosys hierarchy.
`22/22` means **all tests included in this suite**, not every possible
correctness or integration property of a GPU.

## Physical implementation
[Quartus Flow Summary](evidence/beta2_quartus_flow_owner.txt) records
`Successful`, 25,391 LEs, 16,463 registers, 3,283,200 memory bits,
431 embedded 9-bit multipliers. Target `10CL120ZF484I8G`.

## Timing
[TimeQuest scope/values](evidence/beta2_timequest_scope.txt) records
worst Slow 1000mV 100C setup +1.332 ns (20 selected paths, none violated),
positive Hold, Recovery, Removal and minimum pulse margins as shown in the
supplied combined report. Only those observed figures are claimed; a
full Slow/Fast corner review, unconstrained endpoints and external I/O
delays remain a release gate.

## Physical presentation
The lab recording shows a rotating cube, visible hard ground shadow, color
modes and a diagnostic HUD; there is no electrical HDMI/VGA capture nor a
measured 60-unique-frames-per-second guarantee. A shadow visible in a
compressed screenshot is consistent with the new TTU and integrated
math but does not by itself isolate TTU correctness; the digital oracle
and HDL simulation provide additional, distinct evidence.

## Open acceptance gates
- Real UV textures with live texture-coordinate interpolation.
- Programmable IEEE-754 FP32 shader stage with numeric and image oracle.
- Stable timing in all device operating corners and verified I/O timing.
- Active hardware measurement of completed **unique** frames per second.
- Tiny RPG asset import and input mapping, not yet configured.

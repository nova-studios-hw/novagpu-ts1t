# Work to complete the Beta and enter the final 1.0 qualification

1. Close full Slow/Fast setup/hold/recovery/removal/pulse and I/O timing,
   re-running Quartus after each RTL change.
2. Measure unique frame completion vs video presentation and identify
   update limits of the remote visualizer.
3. Connect a real UV texture sampler (TMU) to the live cube's surfaces,
   including per-vertex UV interpolation, wrap/clamp modes, memory access,
   independent image oracle and hardware demonstration.
4. Connect a programmable FP32 shader ISA to actual NEON-fed pixels,
   testing rounding, NaNs/infinities, latency/throughput and determinism.
5. Integrate a command/asset format and test resource arbitration so that
   graphics functionality is used end-to-end, not merely compiled.
6. Only once its assets, license, format and controller mapping are known,
   evaluate Tiny RPG as a workload; no current claim that it runs here.
7. Maintain one active QPF and reproducible digital/FPGA evidence per
   source commit, and maintain a private lab changelog for engineering
   experiments. This Beta is a prototype, not final 1.0 qualification.

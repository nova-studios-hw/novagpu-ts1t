#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../lab"
mkdir -p ../resultados/diagnostico_hdl
run(){
  local name="$1" top="$2" tb="$3"; shift 3
  rm -f "../resultados/$name.vvp" "../resultados/$name.log"
  iverilog -g2012 -Wall -I. -s "$top" -o "../resultados/$name.vvp" "../tests/$tb.v" lane.v ../rtl/*.v
  vvp "../resultados/$name.vvp" "$@" | tee "../resultados/$name.log"
}
for n in scene tmu filter gia vga novagpu_unified; do run "$n" "tb_$n" "tb_$n"; done
run base tb_stage18_two_swaps tb_reference
run ingress tb_host_ingress tb_host_ingress
run cadence tb_host_frame tb_host_frame
run video_rc_0 tb_lane_video_rc tb_lane_video_rc +OFFSET=0
run video_rc_midline tb_lane_video_rc tb_lane_video_rc +OFFSET=203251 +INVERT=1
run video_rc_blank tb_lane_video_rc tb_lane_video_rc +OFFSET=1196327
run video_rc_sync tb_lane_video_rc tb_lane_video_rc +OFFSET=1204513 +DIAG
run scenes_host tb_lane_scenes tb_lane_scenes
run scenes_rom tb_lane_scenes tb_lane_scenes +ROM

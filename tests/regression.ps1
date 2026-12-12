$ErrorActionPreference = 'Stop'
Push-Location (Join-Path $PSScriptRoot '../lab')
try {
    New-Item -ItemType Directory -Force ../resultados/diagnostico_hdl | Out-Null
    $rtl = (Get-ChildItem ../rtl/*.v).FullName
    function Run-Suite([string]$name,[string]$top,[string]$tb,[string[]]$simArgs=@()) {
        $vvp = "../resultados/$name.vvp"
        $log = "../resultados/$name.log"
        Remove-Item $log,$vvp -ErrorAction SilentlyContinue
        & iverilog -g2012 -Wall -I. -s $top -o $vvp "../tests/$tb.v" lane.v @rtl
        if ($LASTEXITCODE -ne 0) { throw "Icarus compilation: $name" }
        & vvp $vvp @simArgs | Tee-Object $log
        if ($LASTEXITCODE -ne 0) { throw "Simulation: $name" }
    }
    foreach ($n in @('scene','tmu','filter','gia','vga','novagpu_unified')) { Run-Suite $n "tb_$n" "tb_$n" }
    Run-Suite 'base' 'tb_stage18_two_swaps' 'tb_reference'
    Run-Suite 'ingress' 'tb_host_ingress' 'tb_host_ingress'
    Run-Suite 'cadence' 'tb_host_frame' 'tb_host_frame'
    Run-Suite 'video_rc_0' 'tb_lane_video_rc' 'tb_lane_video_rc' @('+OFFSET=0')
    Run-Suite 'video_rc_midline' 'tb_lane_video_rc' 'tb_lane_video_rc' @('+OFFSET=203251','+INVERT=1')
    Run-Suite 'video_rc_blank' 'tb_lane_video_rc' 'tb_lane_video_rc' @('+OFFSET=1196327')
    Run-Suite 'video_rc_sync' 'tb_lane_video_rc' 'tb_lane_video_rc' @('+OFFSET=1204513','+DIAG')
    Run-Suite 'scenes_host' 'tb_lane_scenes' 'tb_lane_scenes'
    Run-Suite 'scenes_rom' 'tb_lane_scenes' 'tb_lane_scenes' @('+ROM')
} finally { Pop-Location }

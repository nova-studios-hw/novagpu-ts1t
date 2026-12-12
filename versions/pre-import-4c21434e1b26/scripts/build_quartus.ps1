param([Parameter(Mandatory=$true)][switch]$Rebuild, [string]$QuartusBin = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path (Join-Path $root 'RELEASE_PROVENANCE.json'))) { throw 'The full 1.0 distribution is required.' }
if ($QuartusBin) {
    $qsh = Join-Path $QuartusBin 'quartus_sh.exe'
    if (-not (Test-Path $qsh)) { throw "quartus_sh.exe not found in $QuartusBin" }
} else {
    $qsh = (Get-Command quartus_sh -ErrorAction Stop).Source
}
Write-Warning 'A rebuild may replace the supplied SOF and its reports. Use a separate copy for experiments.'
Push-Location (Join-Path $root 'lab')
try {
    & $qsh --flow compile lane
    if ($LASTEXITCODE -ne 0) { throw 'Quartus compilation failed.' }
    Get-FileHash .\output_files\lane.sof -Algorithm SHA256
    Write-Host 'Review output_files/lane.sta.summary and lane.sta.rpt at all corners before programming.'
} finally { Pop-Location }

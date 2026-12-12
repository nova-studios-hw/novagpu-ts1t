$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path (Join-Path $root 'RELEASE_PROVENANCE.json'))) { throw 'The full 1.0 distribution is required.' }
Get-Command iverilog,vvp -ErrorAction Stop | Out-Null
& (Join-Path $root 'tests/regression.ps1')
if (-not $?) { throw 'RTL regression failed.' }
Write-Host 'Review the fresh logs. Hardware qualification is a separate test.'

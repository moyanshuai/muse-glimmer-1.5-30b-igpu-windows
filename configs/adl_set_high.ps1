# Set AMD Variable Graphics Memory (VGM) to High (16 GB dedicated carveout).
# Correct ADL2 call: mode=1, optionIndex=5. Reboot once afterwards.
# After reboot, Vulkan0 for Radeon 880M should report ~24380 MiB total (~23161 MiB free).

$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot 'adl_vgm.py'

$python = Get-Command python -ErrorAction SilentlyContinue
if (-not $python) { $python = Get-Command py -ErrorAction SilentlyContinue }
if (-not $python) {
  throw 'Python 3 not found. Install Python 3 or run manually: python adl_vgm.py set 1 5'
}

& $python.Source $script set 1 5
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Write-Host 'VGM High written. Reboot Windows once, then verify with: llama-server.exe --list-devices'
<#
  Muse Glimmer 1.5 30B — Windows iGPU (Vulkan) launcher
  Tested on: AMD Ryzen AI 9 H365 + Radeon 880M / 31.1 GiB RAM / Windows 11 x64
  Engine: llama.cpp b13710 Windows Vulkan x64
  Model:  meta-models INT4-Q4_K + g3ortega abliteration LoRA + DFlash-2 drafter + mmproj

  Prerequisite: set AMD Variable Graphics Memory (VGM) to High (16 GiB) and reboot.
  On Windows, Vulkan cannot see the full unified memory without VGM; see README.md.

  Default launch:
    pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\start-muse-glimmer.ps1

  Examples:
    -ExeDir .\llama.cpp
    -ContextSize 131072
    -NoVision
    -ReasoningEffort low
#>
param(
  [string]$ModelDir = '',
  [string]$ExeDir = '',
  [string]$LogDir = '',
  [int]$ContextSize = 262144,
  [switch]$NoVision,
  [int]$DraftNMax = 15,
  [double]$PMin = 0.5,
  [ValidateSet('off', 'low', 'medium', 'high', 'xhigh')]
  [string]$ReasoningEffort = 'off',
  [string]$MainKv = 'q4_0',
  [switch]$DraftKvQ4,
  [switch]$NoLora,
  [int]$Threads = 8,
  [int]$Batch = 2048,
  [int]$UBatch = 512
)
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $ModelDir) { $ModelDir = Join-Path $repoRoot 'models\Muse-Glimmer-1.5-30B' }
if (-not $LogDir) { $LogDir = $repoRoot }

function Resolve-RepoPath([string]$Path, [string]$Base) {
  if (-not [IO.Path]::IsPathRooted($Path)) { $Path = Join-Path $Base $Path }
  if (Test-Path -LiteralPath $Path) { return (Resolve-Path -LiteralPath $Path).Path }
  return $Path
}

$ModelDir = Resolve-RepoPath $ModelDir $repoRoot
$LogDir = Resolve-RepoPath $LogDir $repoRoot
if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }

if (-not $ExeDir) {
  $candidates = @()
  if ($env:LLAMA_CPP_DIR) { $candidates += $env:LLAMA_CPP_DIR }
  $candidates += @(
    (Join-Path $repoRoot 'llama.cpp'),
    (Join-Path (Split-Path -Parent $repoRoot) 'llama.cpp')
  )
  foreach ($c in $candidates) {
    if ($c -and (Test-Path -LiteralPath (Join-Path $c 'llama-server.exe'))) { $ExeDir = $c; break }
  }
}
if (-not $ExeDir) {
  throw '找不到 llama-server.exe。请用 -ExeDir 指定 llama.cpp 解压目录，或把 llama.cpp 放到仓库目录下，或设置环境变量 LLAMA_CPP_DIR。'
}
$ExeDir = Resolve-RepoPath $ExeDir $repoRoot
$exe    = Join-Path $ExeDir 'llama-server.exe'
$model  = Join-Path $ModelDir 'Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf'
$draft  = Join-Path $ModelDir 'dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf'
$lora   = Join-Path $ModelDir 'lora\g3ortega-glimmer15-abliterated-lora.gguf'
$mmproj = Join-Path $ModelDir 'mmproj-Muse-Glimmer-1.5-30B-INT4.gguf'
$port   = 8083
$logOut = Join-Path $LogDir 'srv_muse_glimmer.log'
$logErr = Join-Path $LogDir 'srv_muse_glimmer.log.err'

foreach ($f in @($exe, $model, $draft)) {
  if (-not (Test-Path -LiteralPath $f)) { throw "缺文件: $f" }
}
if (-not $NoLora -and -not (Test-Path -LiteralPath $lora)) { throw "缺文件: $lora （可加 -NoLora 跳过）" }
if (-not $NoVision -and -not (Test-Path -LiteralPath $mmproj)) { throw "缺文件: $mmproj （可加 -NoVision 跳过）" }

# Idempotent: stop any previous llama-server (one Vulkan instance at a time on this iGPU)
Get-CimInstance Win32_Process -Filter "Name='llama-server.exe'" -ErrorAction SilentlyContinue |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 3

$args = @('-m', $model)
if (-not $NoLora) {
  $args += @('--lora', $lora)
}
$args += @(
  '-md', $draft,
  '--spec-type', 'draft-dflash',
  '--spec-draft-n-max', "$DraftNMax",
  '-ngld', '999',
  '-ngl', '999',
  '--no-host',
  '--fit', 'off',
  '-fa', 'on',
  '-c', "$ContextSize",
  '-ctk', $MainKv, '-ctv', $MainKv,
  '-b', "$Batch", '-ub', "$UBatch",
  '-t', "$Threads", '-np', '1',
  '--jinja',
  '--cache-ram', '2048',
  '--ctx-checkpoints', '4',
  '--host', '127.0.0.1', '--port', "$port",
  '-a', 'muse-glimmer-1.5-30b'
)

if ($ReasoningEffort -eq 'off') {
  $args += @('--reasoning', 'off', '--reasoning-budget', '0')
} else {
  $args += @('--reasoning-effort', "$ReasoningEffort")
}

if ($PMin -gt 0) {
  $args += @('--spec-draft-p-min', "$PMin")
}

if ($DraftKvQ4) {
  $args += @('-ctkd', 'q4_0', '-ctvd', 'q4_0')
}

if (-not $NoVision) {
  $args += @('--mmproj', $mmproj, '--no-mmproj-offload')
}

$p = Start-Process -FilePath $exe -ArgumentList $args -PassThru -NoNewWindow `
       -RedirectStandardOutput $logOut `
       -RedirectStandardError  $logErr

Write-Host '正在启动 llama-server，模型加载约需 20-90 秒，请保持窗口打开...'
$ready = $false
for ($i = 0; $i -lt 300; $i++) {
  Start-Sleep -Seconds 2
  try {
    $h = Invoke-RestMethod "http://127.0.0.1:$port/health" -TimeoutSec 3
    if ($h.status -eq 'ok') {
      Write-Host ("就绪: http://127.0.0.1:{0}/v1  模型名 muse-glimmer-1.5-30b  PID {1}" -f $port, $p.Id)
      $ready = $true
      break
    }
  } catch {}
  if ($p.HasExited) { Write-Host "启动失败，看 $logErr 和 $logOut"; exit 1 }
  if (($i % 5) -eq 4) { Write-Host ("仍在加载... 已等待 {0} 秒" -f (($i + 1) * 2)) }
}
if (-not $ready) {
  Write-Host "等待就绪超时（600 秒），请查看 $logErr"
  exit 1
}
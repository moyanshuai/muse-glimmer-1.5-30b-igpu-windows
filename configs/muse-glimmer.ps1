param(
  [Parameter(Position = 0)]
  [ValidateSet('start', 'stop', 'restart', 'status', 'launch')]
  [string]$Action = 'status',
  [switch]$NoVision,
  [string]$ExeDir = '',
  [string]$ReasoningEffort = ''
)
$ErrorActionPreference = 'Stop'

$StartScript = Join-Path $PSScriptRoot 'start-muse-glimmer.ps1'
$LogDir = Split-Path -Parent $PSScriptRoot
$LogErr = Join-Path $LogDir 'srv_muse_glimmer.log.err'
$Port = 8083
$BaseUrl = "http://127.0.0.1:$Port"

function Get-MuseProcesses {
  Get-CimInstance Win32_Process -Filter "Name='llama-server.exe'" -ErrorAction SilentlyContinue
}

function Test-Health {
  try {
    $h = Invoke-RestMethod "$BaseUrl/health" -TimeoutSec 3
    return ($h.status -eq 'ok')
  } catch {
    return $false
  }
}

function Show-Status {
  $procs = @(Get-MuseProcesses)
  if ($procs.Count -eq 0) {
    Write-Host '状态：未运行（没有 llama-server.exe 进程）'
  } else {
    $ok = Test-Health
    Write-Host ("状态：{0}" -f $(if ($ok) { '运行中，健康检查 ok' } else { '进程存在，但健康检查未通过（可能仍在加载）' }))
    Write-Host "接口：$BaseUrl/v1    模型名：muse-glimmer-1.5-30b"
    foreach ($p in $procs) {
      $ws = [math]::Round($p.WorkingSetSize / 1MB)
      Write-Host ("PID {0}  内存 {1} MB" -f $p.ProcessId, $ws)
    }
  }
  $listen = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
  if ($listen) {
    Write-Host ("端口 {0}：被 PID {1} 监听" -f $Port, (($listen | Select-Object -ExpandProperty OwningProcess -Unique) -join ','))
  } else {
    Write-Host ("端口 {0}：未监听" -f $Port)
  }
}

function Stop-Muse {
  $procs = @(Get-MuseProcesses)
  if ($procs.Count -eq 0) {
    Write-Host '已经是停止状态，没有需要关闭的 llama-server.exe。'
    return
  }
  foreach ($p in $procs) {
    Write-Host ("正在关闭 llama-server.exe（PID {0}）..." -f $p.ProcessId)
    Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
  }
  for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep -Milliseconds 500
    if (@(Get-MuseProcesses).Count -eq 0) { break }
  }
  $left = @(Get-MuseProcesses)
  if ($left.Count -gt 0) {
    Write-Host ("警告：仍有进程未退出：{0}" -f (($left.ProcessId) -join ','))
    exit 1
  }
  $still = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
  if ($still) {
    Write-Host ("警告：进程已退出，但端口 {0} 仍被 PID {1} 占用。" -f $Port, (($still.OwningProcess | Select-Object -Unique) -join ','))
    exit 1
  }
  Write-Host '已停止，端口 8083 已释放。'
}

function Start-Muse {
  if (-not (Test-Path -LiteralPath $StartScript)) { throw "找不到启动脚本：$StartScript" }
  $forward = @()
  if ($NoVision) { $forward += '-NoVision' }
  if ($ExeDir) { $forward += @('-ExeDir', $ExeDir) }
  if ($ReasoningEffort) { $forward += @('-ReasoningEffort', $ReasoningEffort) }
  # start-muse-glimmer.ps1 stops old llama-server processes, starts a new one and waits for /health
  & $StartScript @forward
  if (-not (Test-Health)) {
    Write-Host "启动脚本已返回，但健康检查未通过。查看 $LogErr"
    exit 1
  }
  Show-Status
}

function Start-Launch {
  Start-Muse
  $procs = @(Get-MuseProcesses)
  if ($procs.Count -eq 0) {
    Write-Host '未找到 llama-server.exe 进程，无法保持窗口。'
    exit 1
  }
  $serverPid = $procs[0].ProcessId
  Write-Host ''
  Write-Host '服务已启动。保持此窗口打开；关闭此窗口或按 Ctrl+C，服务会随之关闭。'
  try {
    Wait-Process -Id $serverPid -ErrorAction Stop
    Write-Host 'llama-server 已退出。日志末尾：'
    if (Test-Path -LiteralPath $LogErr) {
      Get-Content -LiteralPath $LogErr -Tail 15 -ErrorAction SilentlyContinue
    }
  } finally {
    foreach ($p in @(Get-MuseProcesses)) {
      Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
    }
  }
}

switch ($Action) {
  'status'  { Show-Status }
  'start'   { Start-Muse }
  'stop'    { Stop-Muse }
  'restart' { Stop-Muse; Start-Muse }
  'launch'  { Start-Launch }
}
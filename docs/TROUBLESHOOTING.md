# 常见问题与排查

[简体中文](TROUBLESHOOTING.md) | [English](TROUBLESHOOTING.en.md)

## 1. 启动与显存相关

### `-ngl 999` OOM，Vulkan 只显示 16444 MiB

**原因**：Windows 的 Vulkan 只给核显约一半物理内存的默认预算。

**处理**：运行 `python .\configs\adl_vgm.py set 1 5`，**手动重启 Windows**，再用 `llama-server.exe --list-devices` 确认显示 `24380 MiB, 23161 MiB free`。如果仍然 16444 MiB，检查是否重启、是否跑成 `set 5 0`（那是写回 Minimum）。

### VGM 写入后重启又恢复默认

`ADL2_Adapter_GPUUMACarveoutX2_Set(ctx, adapter, mode, optionIndex, &reboot)` 的第 3 个参数是 `mode`，第 4 个才是选项下标。正确为 `set 1 5`；`set 5 0` 会写入 option 0（Minimum），重启后回到默认。普通权限即可写入并持久化，不需要管理员。

### Vulkan pin memory failed / KV OOM

**原因**：Windows 上 Vulkan 的 pinned host memory 会算进 WDDM 预算。

**处理**：保持 `--no-host`。同时确认脚本没有漏掉它。

### `--fit on` 自动分层出错 / 加载到一半失败

**处理**：使用 `--fit off` 并手动 `-ngl 999 -ngld 999`。本机自动分层不可靠。

### 加载特别慢或启动失败

- 首次加载 20–90 秒正常；看窗口里的“仍在加载…已等待 N 秒”。
- 看仓库根目录日志 `srv_muse_glimmer.log` / `srv_muse_glimmer.log.err`。
- 模型/草稿/LoRA 路径不对会直接抛“缺文件”，按 README 的目录结构放置，或用 `-ModelDir` 指定。
- 找不到 `llama-server.exe`：用 `-ExeDir .\llama.cpp`，或设置环境变量 `LLAMA_CPP_DIR`。

## 2. 生成速度相关

### 提问后几分钟不出字，日志 `n_gen` 已到 2000+

**原因**：模板默认 `reasoning_effort='xhigh'`（强度 512），模型在做超长思考。

**处理**：启动脚本默认已加 `--reasoning off --reasoning-budget 0`。如果改过参数，确认命令里有这两个；不要只传 `--reasoning-effort low` 以外什么都不传。要低强度思考改用 `-ReasoningEffort low`。

### 速度只有 8–10 t/s

- 确认有 `--spec-type draft-dflash --spec-draft-n-max 15 --spec-draft-p-min 0.5`；没有 DFlash 纯解码约 2.7 t/s。
- 确认没有开 `-DraftKvQ4`（实测 coding 掉到 9.10 t/s）。
- 确认没有禁用 Vulkan coopmat（`GGML_VK_DISABLE_COOPMAT` 会让速度全面退化）。
- 确认引擎是 b13710；b13728 在 coding 上实测更慢（9.83 vs 12.29 t/s）。
- 确认线程 `-t 8`，`-ub 512`。
- 关掉 LM Studio、Ollama 或其它大模型服务；它们与本服务不能同时占用核显/统一内存。

### 首轮慢、后面变快

首轮在读取冷页并建草稿上下文；多轮连续测试后还会有 3%–4% 热漂移。用同轮次数据做对比。

### 长对话越来越慢 / 显存不够

256K + q4_0 KV 下余量较小。把 `-ContextSize` 降到 `131072` 或 `65536`，或用 `-NoVision` 省约 1.55 GiB（吞吐基本持平）。

## 3. 网页与接口

### 打开 `http://127.0.0.1:8083/v1` 显示 404

`/v1` 是 OpenAI 兼容 API 前缀，不是页面。网页界面打开 `http://127.0.0.1:8083/`；API 请求发到 `http://127.0.0.1:8083/v1/chat/completions`；健康检查是 `/health`。

### 端口 8083 被占用

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 stop
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 status
```

如果仍被别的进程占用，用 `Get-NetTCPConnection -LocalPort 8083` 找 PID 处理；或改脚本里的端口（同时改客户端地址）。

## 4. 启动脚本相关

### 双击 `muse-glimmer.bat` 后窗口一闪而过 / 打不开

- 确认 `configs` 目录里 `muse-glimmer.bat` 和 `muse-glimmer.ps1` 在一起；
- 确认已安装 PowerShell 7（`pwsh` 在 PATH 中）；
- 从 PowerShell 运行 `pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 launch` 看具体报错。

### 关闭窗口后服务还在 / 有两个服务抢显存

- 本仓库的 `muse-glimmer.bat` 是前台窗口模式：窗口关掉，`llama-server` 会随控制台一起退出并释放 8083。
- 如果之前用 `start` 或旧脚本后台启动过实例，再开窗会先杀掉旧实例，旧窗口会显示“服务已停止，按任意键关闭窗口…”。请保持只开一个启动窗口，或先 `muse-glimmer.ps1 stop` 再开。
- 检查是否还有残留：

```powershell
Get-CimInstance Win32_Process -Filter "Name='llama-server.exe'" | Select-Object ProcessId, CommandLine
```

### 不想让窗口一直开着

用后台模式：

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\start-muse-glimmer.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 stop
```

## 5. 模型与许可

- 本仓库不包含权重；按 README 用 `hf download` 拉取。模型、DFlash、mmproj 来自 `meta-models`（Apache 2.0）；LoRA 来自 `g3ortega`（Apache 2.0 下游适配）。
- 主模型是官方 INT4 Q4_K，不是 BF16；质量差异属于量化预期。
- 如果只想关掉视觉：`-NoVision`，仍需要主模型和 DFlash 草稿文件，不需要 mmproj。
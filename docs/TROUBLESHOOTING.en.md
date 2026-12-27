# Troubleshooting

English | [简体中文](TROUBLESHOOTING.md)

## 1. Startup and VRAM

### `-ngl 999` runs out of memory; Vulkan shows only 16444 MiB

**Cause**: Windows' Vulkan driver defaults to about half of physical RAM as the iGPU budget.

**Fix**: Run `python .\configs\adl_vgm.py set 1 5`, **manually reboot Windows**, then check `llama-server.exe --list-devices` shows `24380 MiB, 23161 MiB free`. If it still shows 16444 MiB, check that you rebooted and did not run `set 5 0` (which writes Minimum).

### VGM reverts after reboot

`ADL2_Adapter_GPUUMACarveoutX2_Set(ctx, adapter, mode, optionIndex, &reboot)` takes `mode` as the 3rd argument and the option index as the 4th. The correct call is `set 1 5`; `set 5 0` writes option 0 (Minimum) and reverts after reboot. Normal user privileges are enough; the setting persists.

### Vulkan pin memory failed / KV OOM

**Cause**: on Windows, Vulkan pinned host memory counts against the WDDM budget.

**Fix**: Keep `--no-host`. Verify the launcher passes it.

### `--fit on` misallocates layers / fails mid-load

**Fix**: Use `--fit off` with manual `-ngl 999 -ngld 999`. Auto layer fitting is unreliable on this machine.

### Loading is very slow or fails

- First load takes 20–90 seconds; watch the “仍在加载…已等待 N 秒” progress lines.
- Check `srv_muse_glimmer.log` and `srv_muse_glimmer.log.err` in the repo root.
- A missing model/drafter/LoRA raises “缺文件”; follow the README layout or pass `-ModelDir`.
- If `llama-server.exe` is not found, pass `-ExeDir .\llama.cpp` or set `LLAMA_CPP_DIR`.

## 2. Speed

### Minutes of silence; log shows `n_gen` above 2000

**Cause**: the chat template defaults to `reasoning_effort='xhigh'` (strength 512), producing very long hidden reasoning.

**Fix**: the launcher already passes `--reasoning off --reasoning-budget 0`. If you changed the arguments, make sure both are present. For light reasoning, use `-ReasoningEffort low`.

### Only 8–10 t/s

- Confirm `--spec-type draft-dflash --spec-draft-n-max 15 --spec-draft-p-min 0.5`; without DFlash pure decode is about 2.7 t/s.
- Confirm `-DraftKvQ4` is off (measured coding drops to 9.10 t/s).
- Do not set `GGML_VK_DISABLE_COOPMAT=1`; it reduces speed across all tasks.
- Use engine b13710; b13728 was slower on coding here (9.83 vs 12.29 t/s).
- Keep `-t 8` and `-ub 512`.
- Close LM Studio, Ollama or other large model services; they compete for the iGPU/unified memory.

### First run slow, later runs faster

The first run reads cold pages and builds draft context; after many runs there is ~3–4% thermal drift. Compare same-session runs.

### Long chats get slower / run out of memory

Headroom at 256K + q4_0 KV is tight. Lower `-ContextSize` to `131072` or `65536`, or use `-NoVision` to save ~1.55 GiB with almost no speed change.

## 3. Web UI and API

### Opening `http://127.0.0.1:8083/v1` returns 404

`/v1` is the OpenAI-compatible API prefix, not a page. Open `http://127.0.0.1:8083/` for the web UI; send API requests to `http://127.0.0.1:8083/v1/chat/completions`; health is `/health`.

### Port 8083 in use

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 stop
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 status
```

If another process owns it, find it with `Get-NetTCPConnection -LocalPort 8083`; or change the port in the scripts and client.

## 4. Launcher scripts

### Double-clicking `muse-glimmer.bat` flashes and closes / does not open

- Confirm `muse-glimmer.bat` and `muse-glimmer.ps1` are together in `configs`;
- Confirm PowerShell 7 is installed (`pwsh` in PATH);
- Run `pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 launch` to see the error.

### Server still running after closing the window / two servers fighting for VRAM

- `muse-glimmer.bat` is foreground-window mode: closing the window terminates `llama-server` with the console and frees port 8083.
- If you previously started a background instance, launching the bat kills the old one first; the old window then shows “服务已停止，按任意键关闭窗口…”. Keep one launcher window, or run `muse-glimmer.ps1 stop` first.
- Check leftovers:

```powershell
Get-CimInstance Win32_Process -Filter "Name='llama-server.exe'" | Select-Object ProcessId, CommandLine
```

### I do not want to keep a window open

Use background mode:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\start-muse-glimmer.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 stop
```

## 5. Models and licensing

- Weights are not bundled; download them with `hf download` as shown in the README. Model, DFlash and mmproj are from `meta-models` (Apache 2.0); the LoRA is from `g3ortega` (Apache 2.0 downstream adapter).
- The main model is official INT4 Q4_K, not BF16; quality differences are expected from quantization.
- To disable vision, pass `-NoVision`: it still needs the main model and DFlash drafter, but not mmproj.
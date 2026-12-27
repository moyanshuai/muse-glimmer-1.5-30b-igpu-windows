# Muse Glimmer 1.5 30B on a Discrete-GPU-Free Laptop (Windows + Vulkan iGPU)

[简体中文](README.md) | **English**

A complete, reproducible setup for running **Muse Glimmer 1.5 30B** (official INT4-Q4_K + g3ortega abliteration LoRA + DFlash-2 drafter + vision projector, **256K context, full offload**) on a **thin laptop with no discrete GPU**, using the AMD iGPU via Vulkan and `llama.cpp`.

**Tested machine**: MECHREVO 15Pro · AMD Ryzen AI 9 H365 (10C/20T Zen 5) · Radeon 880M iGPU · 31.1 GiB RAM · Windows 11 x64 · AMD Adrenalin 26.12.1

**Measured results** (256K, full `-ngl 999 -ngld 999`, q4_0 KV, `p-min 0.5`, `reasoning_effort=low`, single slot):

| Task | decode (tg) | prefill (pp) | DFlash acceptance | Reference: 8945HS + 780M Linux (g3ortega) |
|---|---:|---:|---:|---:|
| coding (complete Python quicksort) | **12.29 t/s** | 49.34 t/s | 64.95% (415/639) | 13.44 t/s |
| tool-calling (read_file) | **25.65 t/s** | 81.86 t/s | 87.83% (101/115) | 23.86 t/s |
| long-context multi-hop (3.1K prompt, answer 2550 correct) | **23.42 t/s** | 83.01 t/s | 87.24% (171/196) | 22.35 t/s |

> Interactive chat defaults to reasoning **off** (`--reasoning off --reasoning-budget 0`). The model's chat template defaults to `xhigh`, which can generate 2000+ reasoning tokens for a trivial question. To reproduce the benchmark table above, launch with `-ReasoningEffort low`.

---

## Quick Start (Windows 10/11 x64)

**Requirements**: 32 GB RAM, ~28 GB free SSD, PowerShell 7, access to GitHub and Hugging Face.

```powershell
git clone https://github.com/moyanshuai/muse-glimmer-1.5-30b-igpu-windows.git
cd muse-glimmer-1.5-30b-igpu-windows
```

### 1. Set AMD VGM to High (once, persistent after reboot)

Windows' Vulkan driver exposes only 16444 MiB of address space to the iGPU by default, so `-ngl 999` OOMs. Set AMD Variable Graphics Memory to High (16 GB dedicated; after reboot Vulkan sees ~24380 MiB):

```powershell
python .\configs\adl_vgm.py set 1 5
# or
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\adl_set_high.ps1
```

**Manually reboot Windows once** (the script does not reboot), then verify:

```powershell
.\llama.cpp\llama-server.exe --list-devices
```

Expected:

```text
Vulkan0: AMD Radeon(TM) 880M Graphics (24380 MiB, 23161 MiB free)
```

> The correct call is `set 1 5` (`mode=1`, `optionIndex=5`). `set 5 0` writes option 0 (Minimum) and silently reverts after reboot. See the header comment of `configs/adl_vgm.py`.

### 2. Download the models (Hugging Face)

Weights are **not** included in this repository. Download into `.\models\Muse-Glimmer-1.5-30B\`:

```powershell
hf download meta-models/Muse-Glimmer-1.5-30B-GGUF `
  Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf `
  dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf `
  mmproj-Muse-Glimmer-1.5-30B-INT4.gguf `
  --local-dir .\models\Muse-Glimmer-1.5-30B

hf download g3ortega/Muse-Glimmer-1.5-30B-Abliterated-780M-GGUF `
  lora/g3ortega-glimmer15-abliterated-lora.gguf `
  --local-dir .\models\Muse-Glimmer-1.5-30B
```

Expected layout:

```text
models/
└── Muse-Glimmer-1.5-30B/
    ├── Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf             15,686,273,440 bytes
    ├── dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf       1,883,980,192 bytes
    ├── mmproj-Muse-Glimmer-1.5-30B-INT4.gguf            1,664,293,760 bytes
    └── lora/
        └── g3ortega-glimmer15-abliterated-lora.gguf        15,563,232 bytes
```

### 3. Download the llama.cpp Windows Vulkan build

Tested build: **b13710** (`1.2.0-dev`, commit `5090ef288`, Windows Vulkan x64):

```powershell
curl.exe -L -o llama-b13710.zip https://github.com/ggml-org/llama.cpp/releases/download/b13710/llama-b13710-bin-win-vulkan-x64.zip
Expand-Archive .\llama-b13710.zip -DestinationPath .\llama.cpp -Force
```

(You may also extract to `$HOME\llama.cpp` and pass `-ExeDir` or set `LLAMA_CPP_DIR`.)

### 4. Start the server

**Option A: double-click `configs\muse-glimmer.bat`** (recommended)

- Opens a window, prints loading progress, keeps running; wait for `就绪: http://127.0.0.1:8083/v1`.
- **Keep the window open while using the server; closing it stops the server and frees port 8083.**
- Loading takes about 20–90 seconds depending on disk cache.

**Option B: PowerShell**

```powershell
# Foreground window mode: closing the window stops the server
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 launch

# Background mode: command returns, stop explicitly
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\start-muse-glimmer.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 status
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 stop
```

Common parameters:

| Parameter | Default | Description |
|---|---|---|
| `-ExeDir` | auto: `.\llama.cpp`, `..\llama.cpp`, or `LLAMA_CPP_DIR` | llama.cpp directory |
| `-ModelDir` | `.\models\Muse-Glimmer-1.5-30B` | model directory |
| `-ContextSize` | `262144` | lower to `131072` or `65536` if memory-tight |
| `-NoVision` | off | skip mmproj, saves ~1.55 GiB with almost no speed change |
| `-ReasoningEffort` | `off` | `off` disables thinking; `low`/`medium`/`high`/`xhigh` map to strength 8/32/256/512 |
| `-PMin` | `0.5` | DFlash draft acceptance threshold (empirical sweet spot) |
| `-DraftNMax` | `15` | max parallel draft tokens per step |
| `-DraftKvQ4` | off | q4_0 draft KV; measured slower on coding, not recommended |
| `-NoLora` | off | skip LoRA (changes output style; comparison only) |
| `-Threads` | `8` | 8 measured better than 10 |
| `-Batch` / `-UBatch` | `2048` / `512` | avoid `-ub 1024` |
| `-MainKv` | `q4_0` | main KV quantization; q8_0 is prone to OOM at 256K |

---

## Web UI and API

- Web chat UI: `http://127.0.0.1:8083/`
- OpenAI-compatible API base: `http://127.0.0.1:8083/v1` (opening `/v1` directly returns 404; it is not a web page)
- Model name: `muse-glimmer-1.5-30b`
- Health: `http://127.0.0.1:8083/health`

```powershell
curl.exe http://127.0.0.1:8083/v1/chat/completions `
  -H "Content-Type: application/json" `
  -d '{"model":"muse-glimmer-1.5-30b","messages":[{"role":"user","content":"Answer in one sentence: what is 1+1?"}],"max_tokens":128,"temperature":0}'
```

---

## Why These Settings

This is a 31.1 GiB unified-memory laptop. The 15.69 GB main model, 1.88 GB drafter, 1.66 GB vision projector, KV cache and compute buffers all have to fit in the ~24 GB Vulkan-visible space. Three things matter most: **give the iGPU more memory via VGM, offload all layers, and multiply tokens per step with DFlash-2**.

| Setting | Value | Why |
|---|---|---|
| VGM | High (16 GB dedicated) | Vulkan visibility 16444 → **24380 MiB**; required for full offload |
| `-ngl 999 -ngld 999` | full offload | main model and drafter on the Vulkan device (880M) |
| `--no-host` | on | **required**: otherwise Vulkan pinned host memory counts against the WDDM budget and causes pin-memory failures / KV OOM |
| `--fit off` | on | auto layer fitting is unreliable on Windows; manual full offload is stable |
| `-fa on` | on | FlashAttention |
| `-c 262144 -ctk q4_0 -ctv q4_0` | 256K | q4_0 KV fits 256K; q8_0 tends to OOM |
| `--spec-type draft-dflash --spec-draft-n-max 15` | DFlash-2 | official drafter; without it pure decode is ~2.7 t/s |
| `--spec-draft-p-min 0.5` | acceptance cutoff | measured sweet spot; coding 8.69 → 12.29 t/s |
| `--mmproj ... --no-mmproj-offload` | vision | keeps vision encoder on CPU to save Vulkan memory; `-NoVision` barely changes throughput and saves 1.55 GiB |
| `-b 2048 -ub 512` | batch | `-ub 1024` and quantized draft KV both reduce speed |
| `-t 8 -np 1` | threads/slots | 8 threads beat 10; one slot owns the 256K KV |
| `--reasoning off --reasoning-budget 0` | thinking off | template default `xhigh` can generate 2000+ tokens on a trivial prompt |
| `--cache-ram 2048 --ctx-checkpoints 4` | cache | reuse session cache and reduce repeated prefill |

### Why `p-min 0.5` matters for DFlash coding

With the default `p-min 0`, `n-max 15` drafts a long block with no pruning; a single wrong branch (common in code with Chinese comments) throws away the whole block, so acceptance is only 23%–30%. Setting `--spec-draft-p-min 0.5` keeps only confident drafts: acceptance rises to 64.95% and coding goes from 8.69 to **12.29 t/s**. Raising it to 0.7 raises acceptance further but drafts become too short and speed drops.

### Reasoning-mode gotcha

The Muse Glimmer 1.5 chat template defaults to:

```jinja
{%- set reasoning_effort = reasoning_effort | default('xhigh', true) -%}
{%- set reasoning_effort_map = {'low': 8, 'medium': 32, 'high': 256, 'xhigh': 512} -%}
```

Without a server-side reasoning flag, every web/API request runs at **xhigh (strength 512)** and produces very long hidden reasoning. In our test a simple "1+1" request reached **2132 tokens without finishing**, looking like a hung server.

This repo's launcher passes:

```text
--reasoning off --reasoning-budget 0
```

With that, "what is 1+1" produces 16 tokens, `reasoning_content` is empty, and the content is a direct answer. For benchmark reproduction use `-ReasoningEffort low` (strength 8), matching the 12.29 / 25.65 / 23.42 numbers.

---

## Benchmarks and A/B Summary

Full tables: [`docs/BENCHMARK.en.md`](docs/BENCHMARK.en.md) (English) / [`docs/BENCHMARK.md`](docs/BENCHMARK.md) (Chinese); machine-readable data: [`data/benchmarks.csv`](data/benchmarks.csv).

| Area | Config | coding | tool | long | Verdict |
|---|---|---:|---:|---:|---|
| Engine | **b13710 (default)** | **12.29** | 25.65 | 23.42 | keep |
| Engine | b13728 Vulkan | 9.83 | 26.16 | 23.28 | same acceptance 64.95% but prefill 33.77, wall 57.38s; slower coding, reject |
| Draft KV | `-DraftKvQ4` | 9.10 | 26.79 | 23.24 | coding acceptance drops to 45.45%, reject |
| p-min | 0.0 (old default) | 8.69 | — | — | acceptance 23.28% |
| p-min | 0.3 / 0.4 / 0.45 | 11.24 / 10.87 / 10.33 | — | — | all below 0.5 |
| p-min | **0.5** | **12.29** | 25.65 | 23.42 | best |
| p-min | 0.55 / 0.7 | 10.50 / 10.92 | — | — | higher acceptance but drafts too short |
| Drafts | `n-max 8` | 9.60 | — | — | not enough parallel drafts |
| Vision | `-NoVision` | 12.34 | 25.68 | 22.60 | same within noise, saves 1.55 GiB |
| LoRA | `-NoLora` | 13.83 (430 tok) | 26.17 | 16.84 (147 tok) | output style/length changed; not a pure LoRA overhead comparison, keep LoRA |
| Vulkan | `GGML_VK_DISABLE_COOPMAT=1` | 8.59 | 16.85 | 14.65 | much slower, do not disable coopmat |
| Threads | `-Threads 10` | 11.97 | — | — | slightly below 8, keep 8 |

A repeat baseline run after many load/test cycles gave coding 11.89 / tool 25.49 / long 22.43 (3–4% thermal drift). Compare runs within the same session.

---

## VGM Details

AMD Variable Graphics Memory is controlled through undocumented ADL2 exports in `atiadlxx.dll` (System32):

- `ADL2_Adapter_GPUUMACarveout_InfoX2_Get(ctx, adapterIndex, buffer)`
- `ADL2_Adapter_GPUUMACarveoutX2_Set(ctx, adapterIndex, mode, optionIndex, &rebootNeeded)`

The first six ints of the `InfoX2` buffer are:

```text
[v2Support, optionCount, DefaultMode, DefaultOption, CurrentMode, CurrentOption]
```

Options on this machine: `0=Minimum(0GB) 1=1GB 2=2GB 3=4GB 4=Medium(8GB) 5=High(16GB) 6=24GB`.

Correct call: `python configs\adl_vgm.py set 1 5` (3rd arg is `mode=1`; 4th arg is option index 5). Reboot manually; normal user privileges suffice. After reboot Vulkan reports `24380 MiB, 23161 MiB free`.

---

## Repository Layout

```text
.
├── README.md / README.en.md
├── LICENSE                    # MIT
├── CHANGELOG.md
├── CONTRIBUTING.md
├── configs/
│   ├── start-muse-glimmer.ps1 # parameterized launcher + health wait + progress
│   ├── muse-glimmer.ps1       # start / stop / restart / status / launch
│   ├── muse-glimmer.bat       # double-click wrapper: open window = start, close = stop
│   ├── adl_vgm.py             # ADL2 VGM query/set
│   └── adl_set_high.ps1       # wrapper for VGM High
├── scripts/
│   ├── bench_three.py         # coding / tool / long benchmark
│   └── coding_bench.py        # full coding generation benchmark
├── docs/
│   ├── BENCHMARK.md / .en.md
│   └── TROUBLESHOOTING.md / .en.md
└── data/
    ├── benchmarks.csv
    └── raw/                   # sanitized raw benchmark outputs
```

## Troubleshooting (see [`docs/TROUBLESHOOTING.en.md`](docs/TROUBLESHOOTING.en.md))

| Symptom | Cause | Fix |
|---|---|---|
| `-ngl 999` OOM / only 16 GB VRAM visible | Windows Vulkan default budget is 16444 MiB | run `adl_vgm.py set 1 5`, reboot, confirm 24380 MiB |
| Vulkan pin memory failed / KV OOM | missing `--no-host` | keep `--no-host` |
| OOM after 1–2 minutes or layer misallocation | `--fit on` is unreliable here | use `--fit off` manual full offload |
| Minutes of silence, log shows `n_gen` 2000+ | template default `reasoning_effort=xhigh` (512) | add `--reasoning off --reasoning-budget 0` or `--reasoning-effort low` |
| `http://127.0.0.1:8083/v1` shows 404 | `/v1` is an API prefix, not a page | open `http://127.0.0.1:8083/`; use `/v1/chat/completions` for API |
| Only 8–10 t/s generation | DFlash off or `p-min 0.5` missing | keep `--spec-type draft-dflash --spec-draft-n-max 15 --spec-draft-p-min 0.5` |
| Duplicate windows / old window says stopped | two launcher instances; new one kills the old server | keep one bat window; close it to free port 8083 before reopening |
| 3–4% slower after many runs | thermal drift / other models using unified memory | close LM Studio/Ollama/etc.; compare same-session runs |

## Scope and Limitations

1. All numbers come from one H365 + 880M Windows 11 laptop with 31.1 GiB RAM. BIOS, driver, power plan, background load and ambient temperature can shift results by ±3%–6%. Use AC power and the high-performance plan.
2. Model weights and upstream artifacts are **not** bundled. The base model, official GGUF, DFlash-2 drafter and mmproj are from `meta-models` (Apache 2.0); the abliteration LoRA is from `g3ortega` (Apache 2.0 downstream adapter).
3. The main model here is official INT4 Q4_K (15.69 GB), not BF16. Slightly lower quality than BF16 is expected; the LoRA only applies a light directional ablation and does not change core capabilities.
4. The reference machine is Linux RADV with 2 GiB carveout + 22 GiB GTT, so all 31 GiB stays available to the OS. Windows VGM High dedicates 16 GiB to the iGPU and leaves ~16 GiB for Windows; 256K works, but very large contexts have less headroom than the Linux reference.

## Credits and Upstream

- Base model: [`meta-models/Muse-Glimmer-1.5-30B`](https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B) / [`meta-models/Muse-Glimmer-1.5-30B-GGUF`](https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B-GGUF)
- Abliteration LoRA and Radeon 780M reference tuning: [`g3ortega/Muse-Glimmer-1.5-30B-Abliterated-780M-GGUF`](https://huggingface.co/g3ortega/Muse-Glimmer-1.5-30B-Abliterated-780M-GGUF)
- Inference engine: [`ggml-org/llama.cpp`](https://github.com/ggml-org/llama.cpp) (b13710 Windows Vulkan x64)

## License

[MIT](LICENSE) © 2026 moyanshuai
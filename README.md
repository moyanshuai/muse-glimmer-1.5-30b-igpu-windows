# Muse Glimmer 1.5 30B 无独显轻薄本配置指南（Windows + Vulkan iGPU）

**简体中文** | [English](README.en.md)

在**无独显轻薄本**上，用 **AMD 核显 Vulkan + llama.cpp** 跑 **Muse Glimmer 1.5 30B**（官方 INT4-Q4_K + g3ortega abliteration LoRA + DFlash-2 草稿 + 视觉投影，**256K 上下文全层卸载**）的完整配置：硬件基线、模型与引擎、每一行启动参数、实测数据、A/B 记录、踩坑与回滚。

**实测机器**：机械革命 15Pro · AMD Ryzen AI 9 H365（10 核 20 线程，Zen 5）· Radeon 880M 核显 · 31.1 GiB 物理内存 · Windows 11 x64 · AMD Adrenalin 26.12.1

**实测成绩**（256K、全层 `-ngl 999 -ngld 999`、q4_0 KV、`p-min 0.5`、`reasoning_effort=low`、单并发）：

| 任务 | decode (tg) | prefill (pp) | DFlash 接受率 | 参考机 8945HS + 780M Linux（g3ortega） |
|---|---:|---:|---:|---:|
| coding（快速排序完整代码） | **12.29 t/s** | 49.34 t/s | 64.95% (415/639) | 13.44 t/s |
| tool-calling（read_file） | **25.65 t/s** | 81.86 t/s | 87.83% (101/115) | 23.86 t/s |
| 长上下文多跳（3.1K prompt，答案 2550 正确） | **23.42 t/s** | 83.01 t/s | 87.24% (171/196) | 22.35 t/s |

> 交互式聊天默认已关闭思考（`--reasoning off --reasoning-budget 0`），避免模板默认 `xhigh` 导致单次生成 2000+ token 的长思考。复现上表数据时请用 `-ReasoningEffort low` 启动，详见「思考模式：最容易被忽略的坑」。

---

## 一键启动（Windows 10/11 x64）

**要求**：32 GB 内存、至少 28 GB 可用 SSD（模型约 18 GB + 引擎 + 页面文件）、PowerShell 7、能访问 GitHub / Hugging Face。

```powershell
git clone https://github.com/moyanshuai/muse-glimmer-1.5-30b-igpu-windows.git
cd muse-glimmer-1.5-30b-igpu-windows
```

不想装 Git：在仓库页点 **Code → Download ZIP**，解压后进入目录。

### 1. 把 AMD VGM 设为 High（只需一次，重启后持久化）

Windows 的 Vulkan 驱动默认只给核显 **16444 MiB** 地址空间，`-ngl 999` 会 OOM。先用仓库脚本把 AMD Variable Graphics Memory 设为 High（16 GB 专用，重启后 Vulkan 可见约 **24380 MiB**）：

```powershell
python .\configs\adl_vgm.py set 1 5
# 或
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\adl_set_high.ps1
```

**手动重启一次 Windows**（脚本不会自动重启），然后验证：

```powershell
.\llama.cpp\llama-server.exe --list-devices
```

预期看到：

```text
Vulkan0: AMD Radeon(TM) 880M Graphics (24380 MiB, 23161 MiB free)
```

> 正确调用是 `set 1 5`（mode=1，optionIndex=5）。写成 `set 5 0` 会写入 Minimum，重启后又回到 16444 MiB。参数顺序与 ADL2 结构见 `configs/adl_vgm.py` 头部注释。

### 2. 下载模型（Hugging Face）

模型权重**不放在本仓库**，请从上游下载到 `.\models\Muse-Glimmer-1.5-30B\`：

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

下载后目录应为：

```text
models/
└── Muse-Glimmer-1.5-30B/
    ├── Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf             15,686,273,440 bytes
    ├── dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf       1,883,980,192 bytes
    ├── mmproj-Muse-Glimmer-1.5-30B-INT4.gguf            1,664,293,760 bytes
    └── lora/
        └── g3ortega-glimmer15-abliterated-lora.gguf        15,563,232 bytes
```

### 3. 下载 llama.cpp Windows Vulkan 构建

实测版本：**b13710**（`1.2.0-dev`，commit `5090ef288`，Windows Vulkan x64）：

```powershell
curl.exe -L -o llama-b13710.zip https://github.com/ggml-org/llama.cpp/releases/download/b13710/llama-b13710-bin-win-vulkan-x64.zip
Expand-Archive .\llama-b13710.zip -DestinationPath .\llama.cpp -Force
```

（也可以解压到 `$HOME\llama.cpp`，启动脚本支持 `-ExeDir` 或环境变量 `LLAMA_CPP_DIR`。）

### 4. 启动服务

**方式 A：双击 `configs\muse-glimmer.bat`**（推荐）

- 打开一个窗口启动服务，显示加载进度；出现 `就绪: http://127.0.0.1:8083/v1` 后即可使用。
- **使用期间保持窗口打开；关闭该窗口即停止服务并释放 8083 端口。**
- 加载时间约 20–90 秒，取决于磁盘缓存。

**方式 B：PowerShell 命令**

```powershell
# 前台窗口模式：关闭窗口即停服务
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 launch

# 后台模式：命令返回后服务继续运行，用 stop 关闭
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\start-muse-glimmer.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 status
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 stop
```

常用参数（传给 `start-muse-glimmer.ps1` 或 `muse-glimmer.ps1 start`）：

| 参数 | 默认 | 说明 |
|---|---|---|
| `-ExeDir` | 自动查找 `.\llama.cpp`、`..\llama.cpp` 或 `LLAMA_CPP_DIR` | llama.cpp 解压目录 |
| `-ModelDir` | `.\models\Muse-Glimmer-1.5-30B` | 模型目录 |
| `-ContextSize` | `262144` | 显存/内存紧张时降到 `131072` 或 `65536` |
| `-NoVision` | 关 | 不加载 mmproj，省约 1.55 GiB 内存，速度基本持平 |
| `-ReasoningEffort` | `off` | `off` 完全关思考；`low`/`medium`/`high`/`xhigh` 对应模板强度 8/32/256/512 |
| `-PMin` | `0.5` | DFlash 草稿接受阈值，甜点值 |
| `-DraftNMax` | `15` | DFlash 每步最大并行草稿数 |
| `-DraftKvQ4` | 关 | 草稿 KV 量化 q4_0；实测 coding 变慢，不建议开 |
| `-NoLora` | 关 | 跳过 LoRA（会改变输出风格，仅用于对比） |
| `-Threads` | `8` | 实测 8 优于 10 |
| `-Batch` / `-UBatch` | `2048` / `512` | 不要用 `-ub 1024` |
| `-MainKv` | `q4_0` | 主 KV 量化；q8_0 在 256K 下容易 OOM |

---

## 接口与网页入口

- Web 聊天界面：`http://127.0.0.1:8083/`
- OpenAI 兼容 API 基地址：`http://127.0.0.1:8083/v1`（直接访问 `/v1` 返回 404 是正常的，它不是网页）
- 模型名：`muse-glimmer-1.5-30b`
- 健康检查：`http://127.0.0.1:8083/health`

```powershell
curl.exe http://127.0.0.1:8083/v1/chat/completions `
  -H "Content-Type: application/json" `
  -d '{"model":"muse-glimmer-1.5-30b","messages":[{"role":"user","content":"用一句话回答：1+1等于几？"}],"max_tokens":128,"temperature":0}'
```

---

## 为什么是这套配置

这是一台 31.1 GiB 统一内存的核显本，模型 15.69 GB + 草稿 1.88 GB + 视觉投影 1.66 GB + KV/计算缓冲全部塞进 24 GB Vulkan 可见空间。核心是三件事：**让 Windows 把更多内存划给核显、全层卸载、用 DFlash-2 放大每步产出**。

| 参数 | 值 | 依据 / 作用 |
|---|---|---|
| VGM | High（16 GB 专用） | Vulkan 可见 16444 → **24380 MiB**；否则全层 OOM |
| `-ngl 999 -ngld 999` | 全层卸载 | 主模型和草稿都放 Vulkan 设备（880M） |
| `--no-host` | 开 | **必需**：否则 Vulkan pinned host memory 会计入 WDDM 预算，导致 pin memory 失败 / KV OOM |
| `--fit off` | 开 | Windows 上自动分层不可靠，手动全层更稳 |
| `-fa on` | 开 | FlashAttention |
| `-c 262144 -ctk q4_0 -ctv q4_0` | 256K | KV 量化后 256K 能装下；q8_0 易 OOM |
| `--spec-type draft-dflash --spec-draft-n-max 15` | DFlash-2 | 官方草稿模型；关闭草稿纯解码只有约 2.7 t/s |
| `--spec-draft-p-min 0.5` | 接受阈值 | 本机实测最佳甜点，coding 从 8.69 → 12.29 t/s（详见下） |
| `--mmproj ... --no-mmproj-offload` | 视觉 | 视觉投影放 CPU，省 Vulkan 内存；`-NoVision` 吞吐几乎不变，省 1.55 GiB |
| `-b 2048 -ub 512` | batch | `-ub 1024` 或草稿 KV 量化都会掉速 |
| `-t 8 -np 1` | 线程/槽 | 8 线程优于 10；单槽独占 256K KV |
| `--reasoning off --reasoning-budget 0` | 关思考 | 模板默认 `xhigh` 会让简单问题生成 2000+ token；关掉后直接回答 |
| `--cache-ram 2048 --ctx-checkpoints 4` | 缓存 | 复用会话缓存，减少重复 prefill |

### DFlash coding 接受率：默认 `p-min 0` 为什么慢

模板默认不剪枝、`n-max 15` 一次猜很长；coding 分支多、中文注释多，一旦中间猜错整块草稿作废，接受率只有 23%–30%。加上 `--spec-draft-p-min 0.5` 后只保留高置信草稿，接受率升到 64.95%，coding 从 8.69 → **12.29 t/s**。继续加严到 0.7 虽然接受率更高，但草稿太短，速度反而下降。

### 思考模式：最容易被忽略的坑

Muse Glimmer 1.5 的 chat template 默认：

```jinja
{%- set reasoning_effort = reasoning_effort | default('xhigh', true) -%}
{%- set reasoning_effort_map = {'low': 8, 'medium': 32, 'high': 256, 'xhigh': 512} -%}
```

如果启动 llama-server 时不传任何 reasoning 参数，网页/API 的每个请求都按 **xhigh（强度 512）** 生成超长思考。实测一个“1+1”级别的请求日志里 `n_gen` 已经到 **2132 token 还没结束**，看起来就像服务卡死。

本仓库启动脚本默认写入：

```text
--reasoning off --reasoning-budget 0
```

实测“1+1等于几”：只生成 16 token，`reasoning_content` 为空，返回 `1+1等于2。`。如果要做基准复现，用 `-ReasoningEffort low` 启动（恢复模板 `low=8` 的思考强度，与 12.29 / 25.65 / 23.42 数据一致）。

---

## 实测数据与 A/B

完整表格、所有配置对比和英文版见 [`docs/BENCHMARK.md`](docs/BENCHMARK.md)；机器可读数据在 [`data/benchmarks.csv`](data/benchmarks.csv)。

### 1. 主基准（b13710 + p-min 0.5 + 视觉 + LoRA + `reasoning_effort=low`）

| 任务 | 生成长度 | decode (tg) | prefill (pp) | DFlash 接受率 | 参考机 8945HS + 780M Linux |
|---|---:|---:|---:|---:|---:|
| coding（快速排序） | 509 tok | **12.29 t/s** | 49.34 t/s | 64.95% (415/639) | 13.44 t/s |
| tool-calling（read_file） | 110 tok | **25.65 t/s** | 81.86 t/s | 87.83% (101/115) | 23.86 t/s |
| 长上下文多跳 | 188 tok | **23.42 t/s** | 83.01 t/s | 87.24% (171/196) | 22.35 t/s |
| 多轮连续测试后的同配置复测（热漂移） | 509 tok | 11.89 t/s | 48.56 t/s | 64.95% (415/639) | — |

> 多轮加载/测速后约有 3%–4% 热漂移，比较请以同轮次数据为准。参考机数据来自 g3ortega 的 Linux RADV（2 GiB carveout + 22 GiB GTT）；本机 Windows VGM High 划 16 GiB 给核显后系统可见内存约 15993 MB，仍能跑通 256K 全层，余量比参考机小。

### 2. DFlash / 引擎 / Vulkan A/B 摘要

| 方向 | 配置 | coding tg | tool tg | long tg | 结论 |
|---|---|---:|---:|---:|---|
| 引擎 | **b13710（默认）** | **12.29** | 25.65 | 23.42 | 保留 |
| 引擎 | b13728 Vulkan | 9.83 | 26.16 | 23.28 | 接受率同为 64.95%，但 prefill 33.77、wall 57.38s，coding 更慢，不采用 |
| 草稿 KV | `-DraftKvQ4` | 9.10 | 26.79 | 23.24 | coding 接受率掉到 45.45%，不采用 |
| p-min | 0.0（原默认） | 8.69 | — | — | 接受率 23.28% |
| p-min | 0.3 / 0.4 / 0.45 | 11.24 / 10.87 / 10.33 | — | — | 均低于 0.5 |
| p-min | **0.5** | **12.29** | 25.65 | 23.42 | 最佳甜点 |
| p-min | 0.55 / 0.7 | 10.50 / 10.92 | — | — | 接受率更高但草稿过短 |
| DFlash n-max | `n-max 8` | 9.60 | — | — | 并行草稿不够 |
| 视觉 | `-NoVision` | 12.34 | 25.68 | 22.60 | 与带视觉持平（噪声内），省 1.55 GiB |
| LoRA | `-NoLora` | 13.83（430 tok） | 26.17 | 16.84（147 tok） | 输出风格变短，速度差来自内容不同，保留 LoRA |
| Vulkan | `GGML_VK_DISABLE_COOPMAT=1` | 8.59 | 16.85 | 14.65 | 全面退化，禁用 coopmat 不可取 |
| 线程 | `-Threads 10` | 11.97 | — | — | 略低于 8 线程，保持 8 |

---

## VGM 原理与正确调用

AMD 的 Variable Graphics Memory（VGM / UMA Carveout）通过系统目录 System32 下 `atiadlxx.dll` 导出的未文档化 ADL2 接口控制：

- `ADL2_Adapter_GPUUMACarveout_InfoX2_Get(ctx, adapterIndex, buffer)`
- `ADL2_Adapter_GPUUMACarveoutX2_Set(ctx, adapterIndex, mode, optionIndex, &rebootNeeded)`

`InfoX2` 缓冲区头部 6 个 int 的顺序是：

```text
[v2Support, optionCount, DefaultMode, DefaultOption, CurrentMode, CurrentOption]
```

本机选项表：`0=Minimum(0GB) 1=1GB 2=2GB 3=4GB 4=Medium(8GB) 5=High(16GB) 6=24GB`。

**正确写法**：`python configs\adl_vgm.py set 1 5`（第 3 参数是 `mode=1`，第 4 参数才是选项下标 5）。写入后需**手动重启**；普通权限即可持久化。重启后 Vulkan 880M 显示 `24380 MiB, 23161 MiB free`。

---

## 仓库结构

```text
.
├── README.md / README.en.md
├── LICENSE                    # MIT
├── CHANGELOG.md
├── CONTRIBUTING.md
├── configs/
│   ├── start-muse-glimmer.ps1 # 参数化启动 + 健康检查 + 加载进度
│   ├── muse-glimmer.ps1       # start / stop / restart / status / launch
│   ├── muse-glimmer.bat       # 双击包装：开窗启动，关窗停服务
│   ├── adl_vgm.py             # ADL2 VGM 查询/设置
│   └── adl_set_high.ps1       # 设为 VGM High 的包装脚本
├── scripts/
│   ├── bench_three.py         # coding / tool / long 三项基准
│   └── coding_bench.py        # coding 完整输出基准
├── docs/
│   ├── BENCHMARK.md / .en.md
│   └── TROUBLESHOOTING.md / .en.md
└── data/
    ├── benchmarks.csv
    └── raw/                   # 复盘用原始基准输出（已脱敏）
```

---

## 常见坑（详见 [`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md)）

| 现象 | 原因 | 处理 |
|---|---|---|
| `-ngl 999` 启动 OOM / 只看到 16 GB 显存 | Windows Vulkan 默认只给核显 16444 MiB | 用 `adl_vgm.py set 1 5`，重启后确认 24380 MiB |
| Vulkan 报 pin memory failed / KV OOM | 没加 `--no-host`，pinned host memory 被计入 WDDM 预算 | 保持 `--no-host` |
| 启动后 1–2 分钟才 OOM 或层分配错乱 | `--fit on` 自动分层不可靠 | 改 `--fit off` 手动全层 |
| 提问后几分钟不出字，日志 `n_gen` 2000+ | 模板默认 `reasoning_effort=xhigh`（512） | 启动加 `--reasoning off --reasoning-budget 0`；或 `--reasoning-effort low` |
| 网页打不开 `http://127.0.0.1:8083/v1` | `/v1` 是 API 前缀不是页面 | 打开 `http://127.0.0.1:8083/`；API 用 `/v1/chat/completions` |
| 生成速度只有 8–10 t/s | 没开 DFlash 或关闭了 `p-min 0.5` | 保持 `--spec-type draft-dflash --spec-draft-n-max 15 --spec-draft-p-min 0.5` |
| 双开海量 `llama-server.exe` / 启动脚本打不开 | 多个启动窗口并存，旧实例被新实例杀掉后停在“服务已停止” | 只保留一个 bat 窗口；关闭窗口即释放 8083 端口后重开 |
| 多轮测试后速度下降 3%–4% | 热漂移 / 后台其他大模型占用统一内存 | 关掉 LM Studio/Ollama 等；同轮次对比 |

---

## 复现要求与限制

1. **硬件口径**：所有数字来自同一台 H365 + 880M Windows 11 笔记本，31.1 GiB 内存；不同 BIOS、驱动、电源模式、后台负载、环境温度会有 ±3%–6% 波动。请插电并开启高性能模式。
2. **模型许可**：Muse Glimmer 1.5 30B 及官方 GGUF、DFlash-2、mmproj 来自 `meta-models`（Apache 2.0）；abliteration LoRA 来自 `g3ortega`（Apache 2.0 下游适配）。本仓库**只包含配置与脚本，不包含任何模型权重**。
3. **量化**：主模型是官方 INT4 Q4_K（15.69 GB），不是 BF16 原版；质量略低于 BF16 是量化预期；LoRA 只做轻量方向消融，不改变主体能力。
4. **系统差异**：参考机是 Linux RADV（2 GiB carveout + 22 GiB GTT，整机 31 GiB 可同时给系统）；Windows 只能 VGM 划 16 GiB 专用给核显，系统可见内存约 16 GiB，256K 下余量较小，长上下文特别大时速度会受内存压力影响。

## 致谢与上游

- 基座模型：[`meta-models/Muse-Glimmer-1.5-30B`](https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B) / [`meta-models/Muse-Glimmer-1.5-30B-GGUF`](https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B-GGUF)
- 消融 LoRA 与 Radeon 780M 基准：[`g3ortega/Muse-Glimmer-1.5-30B-Abliterated-780M-GGUF`](https://huggingface.co/g3ortega/Muse-Glimmer-1.5-30B-Abliterated-780M-GGUF)
- 推理引擎：[`ggml-org/llama.cpp`](https://github.com/ggml-org/llama.cpp)（b13710 Windows Vulkan x64）

## License

[MIT](LICENSE) © 2026 moyanshuai
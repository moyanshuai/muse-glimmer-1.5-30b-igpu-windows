# 基准测试与 A/B 记录

[简体中文](BENCHMARK.md) | [English](BENCHMARK.en.md)

日期：2026-12-27

## 1. 测试环境

| 项目 | 值 |
|---|---|
| 机器 | 机械革命 15Pro（MECHREVO WUJIE Series） |
| CPU | AMD Ryzen AI 9 H365，10 核 20 线程，Zen 5 |
| 核显 | AMD Radeon 880M Graphics（Vulkan，VGM High） |
| 内存 | 31.12 GiB 物理内存；VGM High 后 Windows 可见约 15993 MB |
| Vulkan 可见显存 | `24380 MiB, 23161 MiB free`（VGM 默认时仅 16444 MiB） |
| 系统 | Windows 11 x64，AMD Adrenalin 26.12.1（32.0.32031.5009） |
| 引擎 | llama.cpp **b13710**（`1.2.0-dev`，commit `5090ef288`，Windows Vulkan x64） |
| 主模型 | `Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf`（15,686,273,440 bytes） |
| DFlash 草稿 | `dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf`（1,883,980,192 bytes） |
| 视觉投影 | `mmproj-Muse-Glimmer-1.5-30B-INT4.gguf`（1,664,293,760 bytes） |
| LoRA | `g3ortega-glimmer15-abliterated-lora.gguf`（15,563,232 bytes，F32 Rank-2） |
| 上下文 / KV | 262144 / `-ctk q4_0 -ctv q4_0` |
| 调度 | `-ngl 999 -ngld 999 --no-host --fit off -fa on -b 2048 -ub 512 -t 8 -np 1` |
| 采样 | `temperature=0`，单并发 |

## 2. 主基准

启动条件：`-ReasoningEffort low`（模板强度 8），默认视觉 + LoRA，`--spec-draft-n-max 15 --spec-draft-p-min 0.5`。

测试脚本：

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 stop
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\start-muse-glimmer.ps1 -ReasoningEffort low
python .\scripts\bench_three.py
python .\scripts\coding_bench.py 1500
```

| 任务 | 生成长度 | decode (tg) | prefill (pp) | DFlash 接受率 | 参考机 8945HS + 780M Linux |
|---|---:|---:|---:|---:|---:|
| coding（快速排序，`max_tokens=512`） | 509 tok | **12.29 t/s** | 49.34 t/s | 64.95% (415/639) | 13.44 t/s |
| tool-calling（`read_file`） | 110 tok | **25.65 t/s** | 81.86 t/s | 87.83% (101/115) | 23.86 t/s |
| 长上下文多跳（3.1K prompt，答案 2550） | 188 tok | **23.42 t/s** | 83.01 t/s | 87.24% (171/196) | 22.35 t/s |
| coding（默认 `p-min 0`，调参前） | 512 tok | 10.44 t/s | 46.49 t/s | 29.66% (417/1406) | 13.44 t/s |
| coding 加长（默认 `p-min 0`，调参前，`max_tokens=1500`） | 567 tok | 8.69 t/s | —（prompt 命中缓存） | 23.28% (440/1890) | — |
| 多轮连续测试后的同配置复测（热漂移） | 509 tok | 11.89 t/s | 48.56 t/s | 64.95% (415/639) | — |

说明：

- 调参前 coding 加长输出 `finish_reason=stop`，完整输出 982 字符，代码与两个测试用例均完整生成；8.69 t/s 是 567 token 全程平均。
- 加 `--spec-draft-p-min 0.5` 后 coding 从 10.44 提到 12.29 t/s（+17.7%），DFlash 接受率从 29.66% 提到 64.95%；tool 与长上下文也小幅受益（25.65 / 23.42 t/s），已设为启动脚本默认值。
- 长上下文题答出 `<answer>2550</answer>`，数值正确；tool-calling 返回 1 个合法 `tool_calls`。
- 参考机编码 13.44 t/s 来自它自己的 4 题 coding 套件，DFlash 总接受率 41.5%；本机单题实测调参后 12.29 t/s，已接近参考机。
- 加载后系统 `FreePhysicalMemory` 约 0.3 GB，但 `CommitFree` 约 6 GB，页面文件 24 GB 实际只用了约 0.8 GB，未发生 OOM。256K 全层下不要同时再起其他大模型或大型游戏。
- 多轮连续加载/测速后会有约 3%–4% 热漂移：同一默认配置复测为 coding 11.89 / tool 25.49 / long 22.43（对应 `data/raw/bench_thermal_repeat.txt`）。比较时应以同轮次数据为准。

## 3. DFlash coding 接受率 A/B（同一 coding prompt，max_tokens=1500）

| 配置 | tg (t/s) | 生成长度 | 接受率 | 结论 |
|---|---:|---:|---:|---|
| `p-min 0.0`, `n-max 15`（原默认） | 8.69 | 567 | 23.28% | 草稿块太长且不剪枝，错误累积 |
| `p-min 0.3`, `n-max 15` | 11.24 | 547 | 38.81% | 有提升但仍偏松 |
| `p-min 0.4`, `n-max 15` | 10.87 | 512 | 46.97% | 低于 0.5 |
| `p-min 0.45`, `n-max 15` | 10.33 | 478 | 48.21% | 低于 0.5 |
| **`p-min 0.5`, `n-max 15`（现默认）** | **12.29** | 509 | **64.95%** | 最佳甜点 |
| `p-min 0.55`, `n-max 15` | 10.50 | 493 | 61.39% | 低于 0.5 |
| `p-min 0.7`, `n-max 15` | 10.92 | 606 | 74.28% | 接受率更高但草稿过短，速度反降 |
| `p-min 0.5`, `n-max 8` | 9.60 | 438 | 66.67% | 并行草稿量不够，吞吐下降 |

## 4. 其他加速方向 A/B（b13710 + 默认视觉 + LoRA）

| 方向 | 配置 | coding tg | tool tg | long tg | 结论 |
|---|---|---:|---:|---:|---|
| 引擎 | **b13710（默认）** | **12.29** | 25.65 | 23.42 | 保留 |
| 引擎 | b13728 Vulkan | 9.83 | 26.16 | 23.28 | coding 接受率同为 64.95%（415/639），但 prefill 33.77、wall 57.38s，总体更慢，不采用 |
| 草稿 KV | `-DraftKvQ4`（`-ctkd/-ctvd q4_0`） | 9.10 | 26.79 | 23.24 | coding 接受率掉到 45.45%（370/814），不采用 |
| 视觉 | `-NoVision` | 12.34 | 25.68 | 22.60 | 吞吐与带视觉持平（噪声内），省 1.55 GiB 内存；纯文本任务可用，不做默认 |
| LoRA | `-NoLora` | 13.83（430 tok） | 26.17 | 16.84（147 tok） | 输出风格改变（英文短注释、长题答案变短），速度差异主要来自生成内容不同，不能归因于 LoRA 开销；保留 LoRA |
| Vulkan | `GGML_VK_DISABLE_COOPMAT=1` | 8.59 | 16.85 | 14.65 | 全面退化，禁用 coopmat 不可取 |
| 线程 | `-Threads 10` | 11.97 | — | — | 低于 8 线程的 12.29，保持 8 |

最终保留配置：llama.cpp **b13710** + `-PMin 0.5` + `-Threads 8` + `-Batch 2048 -UBatch 512` + q4_0 主 KV + 默认草稿 KV + 视觉 + LoRA，即 `start-muse-glimmer.ps1` 无额外参数的默认启动（除思考模式默认 `off` 外）。

尚未执行且预期收益有限的方向：主模型 q8_0 KV（显存换带宽，256K 下易 OOM）、batch/ubatch 调参（主要影响 prefill）、LoRA 离线合并（需生成 16GB 新 GGUF 且收益未证实）。

## 5. 思考模式对速度的影响

Muse Glimmer 1.5 的 chat template 默认 `reasoning_effort='xhigh'`，映射表为 `low=8 / medium=32 / high=256 / xhigh=512`。未传服务端 reasoning 参数时，网页/API 请求会按 `xhigh` 生成超长思考；实测简单请求日志里 `n_gen` 已到 2132 token 仍未结束，用户侧表现为“很久不出字”。

本仓库启动脚本默认 `--reasoning off --reasoning-budget 0`。实测“1+1等于几”：

| 模式 | 生成 token | 耗时 | reasoning_content |
|---|---:|---:|---|
| `off`（默认） | 16 | 6.12 s（含 3.9 s 冷 prefill） | 空 |
| 模板默认 `xhigh`（未修复前） | 日志已到 2132+ token 仍未停止 | 数分钟 | 超长思考 |

要复现第 2–4 节的测速数据，使用 `-ReasoningEffort low` 启动，让服务端给模板注入 `low`（强度 8）。

## 6. 口径与限制

- 数据来自同一台机器、同一套模型文件、单并发、`temperature=0`；不同 BIOS、电源模式、后台负载、环境温度会有 ±3%–6% 波动。
- 这是单题/少量固定题的工程测速，不是官方 benchmark，也不能直接与其它机器不同题集的分数做严格排名。
- 参考机数据来自 g3ortega 的 Linux RADV 环境（Ryzen 9 8945HS + Radeon 780M，29 GiB unified，llama.cpp b13526），仅作同量级参考。
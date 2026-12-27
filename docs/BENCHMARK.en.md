# Benchmarks and A/B Notes

English | [简体中文](BENCHMARK.md)

Date: 2026-12-27

## 1. Test environment

| Item | Value |
|---|---|
| Machine | MECHREVO 15Pro (MECHREVO WUJIE Series) |
| CPU | AMD Ryzen AI 9 H365, 10 cores / 20 threads, Zen 5 |
| iGPU | AMD Radeon 880M Graphics (Vulkan, VGM High) |
| RAM | 31.12 GiB physical; after VGM High Windows sees ~15993 MB |
| Vulkan memory | `24380 MiB, 23161 MiB free` (default VGM: 16444 MiB) |
| OS | Windows 11 x64, AMD Adrenalin 26.12.1 (32.0.32031.5009) |
| Engine | llama.cpp **b13710** (`1.2.0-dev`, commit `5090ef288`, Windows Vulkan x64) |
| Main model | `Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf` (15,686,273,440 bytes) |
| DFlash drafter | `dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf` (1,883,980,192 bytes) |
| Vision projector | `mmproj-Muse-Glimmer-1.5-30B-INT4.gguf` (1,664,293,760 bytes) |
| LoRA | `g3ortega-glimmer15-abliterated-lora.gguf` (15,563,232 bytes, F32 Rank-2) |
| Context / KV | 262144 / `-ctk q4_0 -ctv q4_0` |
| Scheduling | `-ngl 999 -ngld 999 --no-host --fit off -fa on -b 2048 -ub 512 -t 8 -np 1` |
| Sampling | `temperature=0`, single slot |

## 2. Main benchmark

Launch condition: `-ReasoningEffort low` (template strength 8), default vision + LoRA, `--spec-draft-n-max 15 --spec-draft-p-min 0.5`.

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\muse-glimmer.ps1 stop
pwsh -NoProfile -ExecutionPolicy Bypass -File .\configs\start-muse-glimmer.ps1 -ReasoningEffort low
python .\scripts\bench_three.py
python .\scripts\coding_bench.py 1500
```

| Task | Generated | decode (tg) | prefill (pp) | DFlash acceptance | Reference: 8945HS + 780M Linux |
|---|---:|---:|---:|---:|---:|
| coding (quicksort, `max_tokens=512`) | 509 tok | **12.29 t/s** | 49.34 t/s | 64.95% (415/639) | 13.44 t/s |
| tool-calling (`read_file`) | 110 tok | **25.65 t/s** | 81.86 t/s | 87.83% (101/115) | 23.86 t/s |
| long-context multi-hop (3.1K prompt, answer 2550) | 188 tok | **23.42 t/s** | 83.01 t/s | 87.24% (171/196) | 22.35 t/s |
| coding, old `p-min 0` default | 512 tok | 10.44 t/s | 46.49 t/s | 29.66% (417/1406) | 13.44 t/s |
| coding, longer output, old `p-min 0` default (`max_tokens=1500`) | 567 tok | 8.69 t/s | — (prompt cached) | 23.28% (440/1890) | — |
| repeat baseline after many load/test cycles (thermal drift) | 509 tok | 11.89 t/s | 48.56 t/s | 64.95% (415/639) | — |

Notes:

- With the old default, the longer coding run ended with `finish_reason=stop`, produced 982 characters of complete code plus two tests; 8.69 t/s is the average over 567 generated tokens.
- Adding `--spec-draft-p-min 0.5` raised coding from 10.44 to 12.29 t/s (+17.7%) and DFlash acceptance from 29.66% to 64.95%; tool and long-context also improved slightly (25.65 / 23.42 t/s). This is now the default in the launcher.
- The long-context task answered `<answer>2550</answer>` (correct); tool-calling returned one valid `tool_calls` entry.
- The reference coding 13.44 t/s comes from its own 4-task coding suite with overall DFlash acceptance 41.5%; this machine reaches 12.29 t/s on a single coding prompt, close to the reference.
- After loading, `FreePhysicalMemory` is ~0.3 GB but `CommitFree` is ~6 GB; the 24 GB page file only used ~0.8 GB. No OOM occurred. Do not run another large model or game alongside the 256K full-offload server.
- After many load/test cycles there is ~3–4% thermal drift: the same default config re-measured 11.89 / 25.49 / 22.43 (see `data/raw/bench_thermal_repeat.txt`). Compare numbers from the same session.

## 3. DFlash coding acceptance A/B (same coding prompt, max_tokens=1500)

| Config | tg (t/s) | Generated | Acceptance | Verdict |
|---|---:|---:|---:|---|
| `p-min 0.0`, `n-max 15` (old default) | 8.69 | 567 | 23.28% | drafts too long, no pruning, errors accumulate |
| `p-min 0.3`, `n-max 15` | 11.24 | 547 | 38.81% | better but still loose |
| `p-min 0.4`, `n-max 15` | 10.87 | 512 | 46.97% | below 0.5 |
| `p-min 0.45`, `n-max 15` | 10.33 | 478 | 48.21% | below 0.5 |
| **`p-min 0.5`, `n-max 15` (current default)** | **12.29** | 509 | **64.95%** | best sweet spot |
| `p-min 0.55`, `n-max 15` | 10.50 | 493 | 61.39% | below 0.5 |
| `p-min 0.7`, `n-max 15` | 10.92 | 606 | 74.28% | higher acceptance but drafts too short, slower |
| `p-min 0.5`, `n-max 8` | 9.60 | 438 | 66.67% | not enough parallel drafts, lower throughput |

## 4. Other acceleration A/B (b13710 + default vision + LoRA)

| Area | Config | coding tg | tool tg | long tg | Verdict |
|---|---|---:|---:|---:|---|
| Engine | **b13710 (default)** | **12.29** | 25.65 | 23.42 | keep |
| Engine | b13728 Vulkan | 9.83 | 26.16 | 23.28 | same acceptance 64.95% (415/639) but prefill 33.77, wall 57.38s; slower overall, reject |
| Draft KV | `-DraftKvQ4` (`-ctkd/-ctvd q4_0`) | 9.10 | 26.79 | 23.24 | coding acceptance drops to 45.45% (370/814), reject |
| Vision | `-NoVision` | 12.34 | 25.68 | 22.60 | same within noise, saves 1.55 GiB; useful for text-only, not default |
| LoRA | `-NoLora` | 13.83 (430 tok) | 26.17 | 16.84 (147 tok) | output style changes (shorter English docstring, shorter long answer); speed difference mostly from content, not a LoRA-overhead comparison; keep LoRA |
| Vulkan | `GGML_VK_DISABLE_COOPMAT=1` | 8.59 | 16.85 | 14.65 | across-the-board regression, do not disable coopmat |
| Threads | `-Threads 10` | 11.97 | — | — | below 8 threads (12.29), keep 8 |

Final kept config: llama.cpp **b13710** + `-PMin 0.5` + `-Threads 8` + `-Batch 2048 -UBatch 512` + q4_0 main KV + default draft KV + vision + LoRA, i.e. `start-muse-glimmer.ps1` defaults (except reasoning defaults to `off` for interactive use).

Not tested (expected limited gain): q8_0 main KV (more bandwidth, OOM risk at 256K), batch/ubatch tuning (mostly prefill), offline LoRA merge (needs a new 16 GB GGUF, unproven gain).

## 5. Impact of reasoning mode

The Muse Glimmer 1.5 chat template defaults to `reasoning_effort='xhigh'`, with mapping `low=8 / medium=32 / high=256 / xhigh=512`. Without a server-side reasoning flag, web/API requests run at `xhigh` and generate very long hidden reasoning. In our test a simple request reached `n_gen` 2132 tokens without finishing—users see minutes of silence.

This repo's launcher defaults to `--reasoning off --reasoning-budget 0`. Measured on "what is 1+1":

| Mode | Generated tokens | Wall time | reasoning_content |
|---|---:|---:|---|
| `off` (default) | 16 | 6.12 s (including 3.9 s cold prefill) | empty |
| Template default `xhigh` (before fix) | log reached 2132+ tokens without stopping | minutes | very long reasoning |

To reproduce sections 2–4, launch with `-ReasoningEffort low` so the server injects `low` (strength 8) into the template.

## 6. Scope and limitations

- Data comes from one machine, one set of model files, single slot, `temperature=0`; BIOS, power plan, background load and ambient temperature can shift results by ±3%–6%.
- These are engineering measurements on one/small fixed prompts, not an official benchmark, and should not be treated as a rigorous cross-machine ranking against different suites.
- Reference numbers come from g3ortega's Linux RADV setup (Ryzen 9 8945HS + Radeon 780M, 29 GiB unified, llama.cpp b13526) and are for same-class reference only.
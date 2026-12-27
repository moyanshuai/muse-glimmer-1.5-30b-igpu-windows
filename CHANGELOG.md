# Changelog

All notable changes to this project are documented here.

## [1.0.0] - 2026-12-27

### Added

- Windows + Vulkan iGPU deployment guide for Muse Glimmer 1.5 30B on a discrete-GPU-free laptop (Ryzen AI 9 H365 + Radeon 880M, 31.1 GiB RAM).
- `configs/start-muse-glimmer.ps1`: parameterized llama.cpp b13710 launcher with full 256K offload, DFlash-2 (`n-max 15`, `p-min 0.5`), optional vision/LoRA/draft-KV switches, loading progress and `/health` wait.
- `configs/muse-glimmer.ps1` and `configs/muse-glimmer.bat`: `start` / `stop` / `restart` / `status` / `launch` control; foreground window mode starts the server and closing the window stops it.
- `configs/adl_vgm.py` and `configs/adl_set_high.ps1`: AMD Variable Graphics Memory (VGM) query/set through ADL2 (`set 1 5` = High 16 GB, reboot required).
- `scripts/bench_three.py`, `scripts/coding_bench.py`: reproducible coding / tool-calling / long-context benchmarks.
- `docs/BENCHMARK.md` and `docs/BENCHMARK.en.md`: full result tables and A/B records (engine b13710 vs b13728, draft KV q4_0, p-min sweep, `-NoVision`, `-NoLora`, coopmat off, thread count).
- `docs/TROUBLESHOOTING.md` and `docs/TROUBLESHOOTING.en.md`: startup, VRAM, speed, API and launcher troubleshooting.
- `data/benchmarks.csv` and `data/raw/bench_thermal_repeat.txt`: machine-readable results and a sanitized repeat-run output.
- `README.md` / `README.en.md`, MIT `LICENSE`, `CONTRIBUTING.md`, issue template and `.gitignore`.

### Notes

- Interactive chat defaults to reasoning **off** (`--reasoning off --reasoning-budget 0`) because the model's chat template defaults to `reasoning_effort='xhigh'` (strength 512), which causes very long hidden reasoning. Use `-ReasoningEffort low` to reproduce benchmark numbers.
- All local absolute paths and personal identifiers were removed before publication; the repository contains configurations and scripts only, no model weights.
"""Three-task benchmark for Muse Glimmer 1.5 30B (llama-server, port 8083).

Tasks:
  1. coding_quicksort   - short Python coding prompt (max 512 tokens)
  2. tool_read_file     - single tool-call prompt (max 512 tokens)
  3. long_5k_multihop   - ~3.1K-token prompt with 50 config chunks, answer 2550

The benchmark body sends "reasoning_effort": "low". To reproduce the numbers in
docs/BENCHMARK.md, start the server with `-ReasoningEffort low` (the default
launcher uses reasoning off for faster interactive chat).

Usage:
    python scripts/bench_three.py
Outputs:
    data/benchmark_results.json
    data/benchmark_results.txt
"""
import json
import time
import urllib.request
import urllib.error
from pathlib import Path

BASE = "http://127.0.0.1:8083/v1/chat/completions"
MODEL = "muse-glimmer-1.5-30b"
DATA_DIR = Path(__file__).resolve().parent.parent / "data"
OUT_JSON = DATA_DIR / "benchmark_results.json"
OUT_TXT = DATA_DIR / "benchmark_results.txt"

TOOLS = [
    {
        "type": "function",
        "function": {
            "name": "read_file",
            "description": "Read a range of lines from a file.",
            "parameters": {
                "type": "object",
                "properties": {
                    "path": {"type": "string"},
                    "start_line": {"type": "integer"},
                    "end_line": {"type": "integer"},
                },
                "required": ["path", "start_line", "end_line"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "grep_search",
            "description": "Search text across files.",
            "parameters": {
                "type": "object",
                "properties": {
                    "query": {"type": "string"},
                    "path": {"type": "string"},
                },
                "required": ["query", "path"],
            },
        },
    },
]

lc_chunks = []
for i in range(1, 51):
    lc_chunks.append(
        f"### FILE: services/worker_{i:02d}/config.py\n"
        f'SERVICE_ID = "worker-{i:02d}"\n'
        f"DEFAULT_POOL_SIZE = {(i % 8) + 4}\n"
        f"HEARTBEAT_MS = {(100 + (i * 17) % 90) * 10}\n"
        f"def jitter_{i:02d}(a): return ((a * {i+3}) % 47) + {i % 11}\n"
        + ("# OVERRIDE: PAYMENT_BASE_TIMEOUT_MS = 450\n" if i == 11 else "")
        + ("# OVERRIDE: PAYMENT_RETRY_COUNT = 3\n" if i == 27 else "")
        + ("# OVERRIDE: PAYMENT_BACKOFF_CAP_MS = 1200  # wait(r) = min(BASE * 2**(r-1), CAP) for r=1..3\n" if i == 43 else "")
    )
lc_prompt = "\n".join(lc_chunks) + "\n\nFind PAYMENT_BASE_TIMEOUT_MS, PAYMENT_RETRY_COUNT, and PAYMENT_BACKOFF_CAP_MS above. Compute the sum of the 3 retry waits (r=1,2,3) in ms. Put ONLY the integer inside <answer>...</answer>."

TESTS = [
    ("coding_quicksort", [
        {"role": "system", "content": "You are an expert Python engineer. Return clean, bug-free Python code inside a single ```python code block."},
        {"role": "user", "content": "用 Python 写一个快速排序函数，并附带两个测试用例。"},
    ], None, 512, 300),
    ("tool_read_file", [
        {"role": "user", "content": "Please read lines 20 to 60 of src/auth/session.py."},
    ], TOOLS, 512, 180),
    ("long_5k_multihop", [
        {"role": "user", "content": lc_prompt},
    ], None, 512, 600),
]

DATA_DIR.mkdir(parents=True, exist_ok=True)
results = []
for name, messages, tools, max_tokens, timeout in TESTS:
    body = {
        "model": MODEL,
        "messages": messages,
        "max_tokens": max_tokens,
        "temperature": 0.0,
        "reasoning_effort": "low",
        "stream": False,
    }
    if tools:
        body["tools"] = tools
    data = json.dumps(body, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(BASE, data=data, headers={"Content-Type": "application/json"})
    t0 = time.perf_counter()
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            resp = json.loads(r.read().decode("utf-8"))
        wall = time.perf_counter() - t0
        tim = resp.get("timings", {})
        msg = resp["choices"][0]["message"]
        rec = {
            "name": name,
            "ok": True,
            "wall_s": round(wall, 2),
            "tg_tps": round(tim.get("predicted_per_second", 0.0), 2),
            "pp_tps": round(tim.get("prompt_per_second", 0.0), 2),
            "predicted_n": tim.get("predicted_n", 0),
            "prompt_n": tim.get("prompt_n", 0),
            "draft_n_accepted": tim.get("draft_n_accepted", 0),
            "draft_n": tim.get("draft_n", 0),
            "draft_acceptance": round(tim.get("draft_n_accepted", 0) / tim.get("draft_n", 1), 4) if tim.get("draft_n") else None,
            "content_preview": (msg.get("content") or "")[:160],
            "tool_calls": len(msg.get("tool_calls") or []),
        }
    except Exception as e:
        rec = {"name": name, "ok": False, "error": repr(e), "wall_s": round(time.perf_counter() - t0, 2)}
    results.append(rec)
    print(json.dumps(rec, ensure_ascii=False), flush=True)

OUT_JSON.write_text(json.dumps(results, ensure_ascii=False, indent=2), encoding="utf-8")
lines = []
for r in results:
    if r.get("ok"):
        lines.append(
            f"{r['name']}: tg={r['tg_tps']} t/s  pp={r['pp_tps']} t/s  "
            f"gen={r['predicted_n']} tok  prompt={r['prompt_n']} tok  wall={r['wall_s']}s  "
            f"draft_accept={r['draft_acceptance']} ({r['draft_n_accepted']}/{r['draft_n']})"
        )
    else:
        lines.append(f"{r['name']}: FAILED {r.get('error')}")
OUT_TXT.write_text("\n".join(lines) + "\n", encoding="utf-8")
print("WROTE", OUT_TXT, flush=True)
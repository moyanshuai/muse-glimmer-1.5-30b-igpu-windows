"""Coding-generation benchmark (complete answer, max_tokens default 1500).

The body sends "reasoning_effort": "low". To reproduce the numbers in
docs/BENCHMARK.md, start the server with `-ReasoningEffort low`.

Usage:
    python scripts/coding_bench.py [max_tokens]
"""
import json
import sys
import time
import urllib.request

url = "http://127.0.0.1:8083/v1/chat/completions"
body = {
    "model": "muse-glimmer-1.5-30b",
    "messages": [
        {"role": "system", "content": "You are an expert Python engineer. Return clean, bug-free Python code inside a single ```python code block."},
        {"role": "user", "content": "用 Python 写一个快速排序函数，并附带两个测试用例。"},
    ],
    "max_tokens": int(sys.argv[1]) if len(sys.argv) > 1 else 1500,
    "temperature": 0.0,
    "reasoning_effort": "low",
    "stream": False,
}
req = urllib.request.Request(url, data=json.dumps(body, ensure_ascii=False).encode(), headers={"Content-Type": "application/json"})
t0 = time.perf_counter()
with urllib.request.urlopen(req, timeout=600) as r:
    resp = json.loads(r.read().decode())
wall = time.perf_counter() - t0
ch = resp["choices"][0]
tim = resp.get("timings", {})
acc = tim.get("draft_n_accepted", 0)
dn = tim.get("draft_n", 0)
content = ch["message"].get("content") or ""
print(json.dumps({
    "wall_s": round(wall, 2),
    "finish_reason": ch.get("finish_reason"),
    "tg_tps": round(tim.get("predicted_per_second", 0.0), 2),
    "pp_tps": round(tim.get("prompt_per_second", 0.0), 2),
    "predicted_n": tim.get("predicted_n", 0),
    "prompt_n": tim.get("prompt_n", 0),
    "draft_n_accepted": acc,
    "draft_n": dn,
    "draft_acceptance": round(acc / dn, 4) if dn else None,
    "content_len": len(content),
}, ensure_ascii=False))
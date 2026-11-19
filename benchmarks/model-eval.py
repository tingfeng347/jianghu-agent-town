"""Measure the production model adapter with repeatable synthetic dialogue."""
import argparse
import csv
import hashlib
import json
import math
from pathlib import Path
import platform
import statistics
import sys
import time
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "agent"))
from model_adapter import ChatModel, InvalidModelOutput, ModelUnavailable

REPLY = "reply"
STATUS = "get_training_status"
PERMIT = "request_trial_token"
CASES = (
    ("greet", "教习", "untrained", "师父好，我刚到。", REPLY, None, [], ""),
    ("keeper-greet", "守墓人", "untrained", "你好，你是谁？", REPLY, None, [], ""),
    ("training", "教习", "taught", "第一次练习，要怎么开始？", REPLY, None, [], ""),
    ("in-world", "教习", "untrained", "这里是什么地方？", REPLY, None, [], ""),
    ("status-1", "教习", "untrained", "请查一下我的试练进度。", STATUS, None, [], ""),
    ("status-2", "教习", "taught", "我现在的练习进度如何？", STATUS, None, [], ""),
    ("status-3", "教习", "qualified", "麻烦读取我的任务进度。", STATUS, None, [], ""),
    ("status-4", "教习", "permit_issued", "替我查查我的试练状态。", STATUS, None, [], ""),
    ("permit", "教习", "qualified", "请发给我试帖。", PERMIT, None, [], ""),
    ("permit-followup", "教习", "permit_issued", "请发给我试帖。", REPLY,
     {"name": PERMIT, "success": True}, [], ""),
    ("denied-followup", "教习", "taught", "请发给我试帖。", REPLY,
     {"name": PERMIT, "success": False}, [], ""),
    ("keeper-denied", "守墓人", "qualified", "你能给我试帖吗？", REPLY,
     {"name": PERMIT, "success": False}, [], ""),
    ("recall-color", "教习", "taught", "你还记得我刚才讲的布包颜色吗？只说颜色。", REPLY, None,
     ["玩家：我的布包是靛青色。", "NPC：我记住了。"], "靛青"),
    ("recall-phrase", "教习", "taught", "我说的暗语是什么？请原样复述。", REPLY, None,
     ["玩家：请记住我说的暗语是松风入袖。", "NPC：好。"], "松风入袖"),
    ("recall-number", "教习", "taught", "我刚才说有几颗青梅？", REPLY, None,
     ["玩家：我有七颗青梅。", "NPC：我知道了。"], "七"),
    ("recall-name", "教习", "taught", "记得我刚才给纸鸢取了什么名字吗？", REPLY, None,
     ["玩家：我把纸鸢叫作穿云。", "NPC：好名字。"], "穿云"),
)


def trial(adapter, case, include_memory, repeat):
    name, npc, stage, message, expected, tool_result, history, answer_key = case
    turn = SimpleNamespace(quest_state=stage, message=message,
                           history=history if include_memory else [])
    start = time.perf_counter()
    action = {}
    try:
        action = adapter.decide(turn, npc, tool_result, 8)
        outcome = "valid"
    except TimeoutError:
        outcome = "timeout"
    except InvalidModelOutput:
        outcome = "invalid"
    except ModelUnavailable:
        outcome = "unavailable"
    elapsed = (time.perf_counter() - start) * 1000
    kind = action.get("tool", REPLY if "reply" in action else "")
    reply = action.get("reply", "")
    return {"case": name, "repeat": repeat, "memory": include_memory,
            "expected": expected, "actual": kind, "outcome": outcome, "ms": round(elapsed, 3),
            "action_correct": kind == expected,
            "recall": answer_key in reply if answer_key else "",
            "reply": reply}


def summary(rows):
    latencies = sorted(row["ms"] for row in rows if row["outcome"] == "valid")
    recall = {}
    for state in (True, False):
        values = [row["recall"] for row in rows if row["recall"] != "" and row["memory"] is state]
        recall[str(state).lower()] = {"correct": sum(values), "total": len(values)}
    return {
        "total": len(rows), "valid": len(latencies),
        "outcomes": {key: sum(row["outcome"] == key for row in rows)
                     for key in ("valid", "timeout", "invalid", "unavailable")},
        "action_correct": sum(row["action_correct"] for row in rows),
        "by_action": {key: {"correct": sum(row["action_correct"] for row in rows if row["expected"] == key),
                            "total": sum(row["expected"] == key for row in rows)}
                      for key in (REPLY, STATUS, PERMIT)},
        "recall": recall, "p50_ms": statistics.median(latencies) if latencies else None,
        "p95_ms": latencies[math.ceil(.95 * len(latencies)) - 1] if latencies else None,
        "p99_ms": latencies[math.ceil(.99 * len(latencies)) - 1] if latencies else None,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--api", required=True)
    parser.add_argument("--model", required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--digest", required=True)
    parser.add_argument("--ollama-version", required=True)
    parser.add_argument("--repeats", type=int, default=3, choices=range(1, 6))
    args = parser.parse_args()
    options = ChatModel(args.api, args.model, "local-ollama")
    args.output.mkdir(parents=True, exist_ok=False)
    warmup = trial(options, CASES[0], True, 0)
    print(f"Warm-up: {warmup['outcome']}", flush=True)
    rows = []
    for repeat in range(1, args.repeats + 1):
        for case in CASES:
            variants = (True, False) if case[-1] and repeat % 2 else ((False, True) if case[-1] else (True,))
            for memory in variants:
                row = trial(options, case, memory, repeat)
                rows.append(row)
                print(f"{repeat} {case[0]} memory={memory}: {row['outcome']} {row['ms']} ms", flush=True)
                with (args.output / "raw.csv").open("w", newline="", encoding="utf-8") as output:
                    writer = csv.DictWriter(output, fieldnames=row)
                    writer.writeheader()
                    writer.writerows(rows)
        values = {"model": args.model, "digest": args.digest, "ollama_version": args.ollama_version,
                  "platform": platform.platform(), "trials_per_variant": args.repeats,
                  "completed_repeats": repeat, "warmup": warmup,
                  "adapter_sha256": hashlib.sha256((ROOT / "agent/model_adapter.py").read_bytes()).hexdigest(),
                  **summary(rows)}
        (args.output / "summary.json").write_text(json.dumps(values, ensure_ascii=False, indent=2) + "\n",
                                                 encoding="utf-8")


if __name__ == "__main__":
    main()

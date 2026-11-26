"""Fixed-arrival benchmark against isolated local game and Agent processes."""
import argparse
import asyncio
from contextlib import suppress
import csv
from datetime import datetime, timezone
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import selectors
import struct
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from smoke import choose_port, running, wait_for_game

FRAME_LIMIT = 64 * 1024


async def request(reader, writer, op, request_id, fields=None):
    body = json.dumps({"id": request_id, "op": op, **(fields or {})}).encode("utf-8")
    writer.write(struct.pack("!I", len(body)) + body)
    await writer.drain()
    size, = struct.unpack("!I", await asyncio.wait_for(reader.readexactly(4), 5))
    if not 0 < size <= FRAME_LIMIT:
        raise ValueError("invalid response frame")
    reply = json.loads(await asyncio.wait_for(reader.readexactly(size), 2))
    if reply.get("id") != request_id:
        raise ValueError("mismatched response ID")
    return reply


async def authenticate(port):
    reader, writer = await asyncio.open_connection("127.0.0.1", port)
    try:
        if not (await request(reader, writer, "guest", "guest")).get("ok"):
            raise ConnectionError("could not create isolated benchmark guest")
    except BaseException:
        writer.close()
        await writer.wait_closed()
        raise
    return reader, writer


def process_sample(pids):
    sample = {}
    for name, pid in pids.items():
        stat = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
        sample[name] = {"ticks": int(stat[11]) + int(stat[12]),
                        "rss_kib": int(stat[21]) * os.sysconf("SC_PAGE_SIZE") // 1024}
    return sample


async def run_case(port, options, rate, chat_rate, run, pids):
    loop = asyncio.get_running_loop()
    status_lane = asyncio.Queue(maxsize=options.connections)
    chat_lane = asyncio.Queue(maxsize=8)
    rows = []
    count = 0
    dispatch_end = 0.0
    resource_samples = []

    async def worker(lane, op, index, ready):
        try:
            peer = await authenticate(port)
        except Exception as error:
            ready.set_exception(error)
            return
        ready.set_result(None)
        try:
            while True:
                job = await lane.get()
                if job is None:
                    return
                request_no, planned, measured = job
                started = loop.time()
                timing = {}
                try:
                    if peer is None:
                        peer = await authenticate(port)
                    started = loop.time()
                    fields = {"npc": "instructor", "message": "你好"} if op == "chat" else {}
                    result = await request(*peer, op, f"{op}-{index}-{request_no}", fields)
                    outcome = "ok" if result.get("ok") else result.get("error", "protocol_error")
                    if result.get("degraded"):
                        outcome = "degraded"
                    timing = result.get("timing_us", {})
                except (OSError, asyncio.IncompleteReadError, asyncio.TimeoutError, ValueError) as exc:
                    outcome = "client_timeout" if isinstance(exc, asyncio.TimeoutError) else "client_io"
                    if peer:
                        peer[1].close()
                        with suppress(OSError):
                            await peer[1].wait_closed()
                    peer = None
                if measured:
                    rows.append((op, request_no, outcome, (loop.time() - planned) * 1000,
                                 (started - planned) * 1000, timing.get("db_queue", ""),
                                 timing.get("db_work", "")))
        finally:
            if peer:
                peer[1].close()
                with suppress(OSError):
                    await peer[1].wait_closed()

    async def producer(lane, op, arrival_rate, start):
        nonlocal count, dispatch_end
        duration = options.warmup + options.duration
        for index in range(arrival_rate * duration):
            intended = start + index / arrival_rate
            await asyncio.sleep(max(0, intended - loop.time()))
            measured = index >= arrival_rate * options.warmup
            if op == "status" and measured:
                count += 1
            if loop.time() >= start + duration:
                if measured:
                    rows.append((op, index, "scheduler_late", "", "", "", ""))
                continue
            try:
                lane.put_nowait((index, intended, measured))
            except asyncio.QueueFull:
                if measured:
                    rows.append((op, index, "client_drop", "", "", "", ""))
        dispatch_end = max(dispatch_end, loop.time())

    jobs = []
    ready = []
    for lane, operation, size in ((status_lane, "status", options.connections),
                                 (chat_lane, "chat", 4 if chat_rate else 0)):
        for index in range(size):
            signal = loop.create_future()
            ready.append(signal)
            jobs.append(asyncio.create_task(worker(lane, operation, index, signal)))
    try:
        await asyncio.gather(*ready)
        start = loop.time() + 0.05

        async def sample_resources():
            window = start + options.warmup
            for offset in range(options.duration * 4 + 1):
                await asyncio.sleep(max(0, window + offset / 4 - loop.time()))
                resource_samples.append({"time_seconds": loop.time() - window, **process_sample(pids)})

        producers = [producer(status_lane, "status", rate, start)]
        if chat_rate:
            producers.append(producer(chat_lane, "chat", chat_rate, start))
        await asyncio.gather(*producers, sample_resources())
        for _ in range(options.connections):
            await status_lane.put(None)
        if chat_rate:
            for _ in range(4):
                await chat_lane.put(None)
        await asyncio.gather(*jobs)
        return rows, {"run": run, "planned_status": count, "scheduler_overrun_ms":
                      max(0.0, (dispatch_end - start - options.warmup - options.duration) * 1000)}, resource_samples
    finally:
        for job in jobs:
            if not job.done():
                job.cancel()
        await asyncio.gather(*jobs, return_exceptions=True)


def percentile(values, p):
    return values[math.ceil(p * len(values)) - 1] if values else None


def summarize(rows, op, seconds):
    selected = [row for row in rows if row[0] == op]
    latencies = sorted(row[3] for row in selected if row[2] == "ok")
    launched = sum(row[2] not in ("client_drop", "scheduler_late") for row in selected)
    return {
        "scheduled": len(selected), "launched": launched, "ok": len(latencies),
        "goodput_qps": round(len(latencies) / seconds, 3),
        "p50_ms": percentile(latencies, .50), "p95_ms": percentile(latencies, .95),
        "p99_ms": percentile(latencies, .99),
        "outcomes": {value: sum(row[2] == value for row in selected)
                     for value in sorted({row[2] for row in selected})},
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--server", type=Path, default=ROOT / "build/bench-release/zhongnan_server")
    parser.add_argument("--rates", nargs="+", type=int, default=[250, 1000, 2500])
    parser.add_argument("--connections", type=int, default=48)
    parser.add_argument("--warmup", type=int, default=2)
    parser.add_argument("--duration", type=int, default=6)
    parser.add_argument("--repeats", type=int, default=3)
    parser.add_argument("--mixed-rate", type=int, default=1000)
    parser.add_argument("--chat-rate", type=int, default=2)
    parser.add_argument("--mock-delay-ms", type=int, default=350)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--revision", help="Commit or working tree identifier for the tested binary")
    parser.add_argument("--against", type=Path, help="Pair each run with this candidate binary")
    parser.add_argument("--against-revision", help="Commit or working tree identifier for the candidate")
    options = parser.parse_args()
    if not 1 <= options.connections <= 128 or min(
            *options.rates, options.duration, options.repeats, options.mixed_rate, options.chat_rate) < 1:
        parser.error("invalid connections or test rate/duration")
    if not 0 <= options.warmup or not 0 <= options.mock_delay_ms <= 1000:
        parser.error("invalid warmup or Mock delay")
    options.output.mkdir(parents=True, exist_ok=False)
    binaries = {"baseline" if options.against else "single": (options.server, options.revision)}
    if options.against:
        binaries["candidate"] = (options.against, options.against_revision)
    model = next((line.split(":", 1)[-1].strip()
                 for line in Path("/proc/cpuinfo").read_text().splitlines() if line.startswith("model name")), "")
    settings = {"time_utc": datetime.now(timezone.utc).isoformat(), "host_cpu": model,
                "kernel": platform.release(), "python": platform.python_version(),
                "connections": options.connections, "warmup_seconds": options.warmup,
                "measurement_seconds": options.duration, "repeats": options.repeats,
                "mixed_mock_delay_ms": options.mock_delay_ms, "revision": options.revision,
                "trace_status": "ZHONGNAN_TRACE_STATUS" in os.environ,
                "binaries": {label: {"revision": revision, "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}
                             for label, (path, revision) in binaries.items()},
                "resource_sample_interval_seconds": 0.25, "cases": []}
    cases = [(rate, 0) for rate in options.rates] + [(options.mixed_rate, options.chat_rate)]
    for rep in range(1, options.repeats + 1):
        order = list(binaries) if rep % 2 else list(reversed(binaries))
        for rate, chat_rate, label in ((rate, chat, label) for rate, chat in cases for label in order):
            suffix = "" if label == "single" else f"-{label}"
            name = f"status{rate}-chat{chat_rate}-r{rep}{suffix}"
            server, _ = binaries[label]
            with tempfile.TemporaryDirectory(dir=options.output) as temporary:
                cmd = [sys.executable, "-B", str(ROOT / "agent/rpc_server.py"), "--port", "0",
                       "--delay-ms", str(options.mock_delay_ms if chat_rate else 0)]
                with running(cmd) as agent, selectors.DefaultSelector() as ready:
                    ready.register(agent.stdout, selectors.EVENT_READ)
                    if not ready.select(timeout=8):
                        raise RuntimeError("Agent did not report its port within 8 seconds")
                    agent_port = int(agent.stdout.readline())
                    port = choose_port()
                    with running([str(server.resolve()), str(port), str(agent_port),
                                  str(Path(temporary).resolve() / "bench.sqlite3")]) as game:
                        wait_for_game(game, port)
                        pids = {"cpp": game.pid, "agent": agent.pid, "load": os.getpid()}
                        rows, info, samples = asyncio.run(run_case(port, options, rate, chat_rate, name, pids))
            (options.output / f"{name}-resources.json").write_text(
                json.dumps(samples, indent=2) + "\n", encoding="utf-8")
            first, last = samples[0], samples[-1]
            seconds = last["time_seconds"] - first["time_seconds"]
            info["resources"] = {name: {
                "cpu_percent_one_core": round(100 * (last[name]["ticks"] - first[name]["ticks"])
                                              / os.sysconf("SC_CLK_TCK") / seconds, 2),
                "peak_sampled_rss_kib": max(sample[name]["rss_kib"] for sample in samples),
            } for name in pids}
            with (options.output / f"{name}.csv").open("w", newline="") as table:
                writer = csv.writer(table)
                writer.writerow(("op", "number", "result", "from_schedule_ms", "start_lag_ms",
                                 "db_queue_us", "db_work_us"))
                writer.writerows(rows)
            info.update(binary=label, rate_status=rate, rate_chat=chat_rate,
                        status=summarize(rows, "status", options.duration))
            if chat_rate:
                info["chat"] = summarize(rows, "chat", options.duration)
            settings["cases"].append(info)
            (options.output / "summary.json").write_text(json.dumps(settings, indent=2) + "\n", encoding="utf-8")
            status = info["status"]
            p95 = "N/A" if status["p95_ms"] is None else f"{status['p95_ms']:.2f} ms"
            p99 = "N/A" if status["p99_ms"] is None else f"{status['p99_ms']:.2f} ms"
            print(f"{name}: {status['goodput_qps']:.1f} QPS P95={p95} P99={p99} {status['outcomes']}", flush=True)


if __name__ == "__main__":
    main()

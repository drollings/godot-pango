#!/usr/bin/env python3
"""Paired baseline-vs-final simulation/draw benchmark.

Extracts the baseline commit tree (git archive HEAD at audit start, which
is still HEAD because no commits were made during the work) and runs the
identical shared driver (tools/final_bench_driver.gd, public APIs only) in
baseline and candidate trees, interleaved on the same host/session.
"""

from __future__ import annotations

import argparse
import json
import os
import random
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DRIVER_SRC = ROOT / "tools" / "final_bench_driver.gd"


def make_inputs(seed: int, ticks: int) -> list[list]:
    rng = random.Random(seed)
    events: list[list] = []
    held = [0, 1]
    dirs = [[1, 0], [-1, 0], [0, 1], [0, -1]]
    for tick in range(ticks):
        if tick % 17 == 0:
            held = rng.choice(dirs)
            events.append([tick, held[0], held[1], False])
        if tick % 113 == 0 and tick > 0:
            events.append([tick, held[0], held[1], True])
    return events


def run_godot(tree: Path, args: list[str], home: Path, headless: bool = True, timeout: int = 600) -> tuple[int, str]:
    env = dict(os.environ)
    env["HOME"] = str(home)
    env["XDG_CONFIG_HOME"] = str(home / ".config")
    cmd = ["godot"]
    if headless:
        cmd.append("--headless")
    cmd += ["--path", str(tree), "--script", "res://tools/final_bench_driver.gd", "--", *args]
    proc = subprocess.run(cmd, cwd=str(tree), env=env, capture_output=True, text=True, timeout=timeout, check=False)
    return proc.returncode, proc.stdout + proc.stderr


def stats(values: list[float]) -> dict:
    if not values:
        return {"mean": 0.0, "p50": 0.0, "p95": 0.0, "p99": 0.0, "max": 0.0}
    ordered = sorted(values)
    def pct(p: float) -> float:
        idx = min(len(ordered) - 1, int(p * len(ordered)))
        return ordered[idx]
    return {
        "mean": sum(ordered) / len(ordered),
        "p50": pct(0.50),
        "p95": pct(0.95),
        "p99": pct(0.99),
        "max": ordered[-1],
    }


def bench_round(tree: Path, round_num: int, inputs_path: Path, home: Path) -> dict:
    rc, out = run_godot(tree, [f"--round={round_num}", f"--inputs={inputs_path}"], home)
    if rc != 0:
        raise RuntimeError(f"bench driver failed rc={rc}: {out[-1500:]}")
    m = re.search(r"BENCH_JSON:(\{.*\})", out)
    if not m:
        raise RuntimeError(f"no BENCH_JSON in output: {out[-1500:]}")
    data = json.loads(m.group(1))
    per_tick = [float(v) / 30.0 for v in data["batch_us"]]
    return {"round": round_num, "ticks": data["ticks"], "round_over": bool(data["round_over"]), "per_tick_us": stats(per_tick)}


def bench_frames(tree: Path, round_num: int, home: Path) -> dict:
    rc, out = run_godot(tree, [f"--round={round_num}", "--frames=300"], home, headless=False, timeout=300)
    if rc != 0:
        raise RuntimeError(f"frame bench failed rc={rc}: {out[-1500:]}")
    m = re.search(r"BENCH_FRAMES_JSON:(\{.*\})", out)
    if not m:
        raise RuntimeError(f"no BENCH_FRAMES_JSON in output: {out[-1500:]}")
    return json.loads(m.group(1))


def ratio(a: float, b: float) -> float:
    return float(a) / float(b) if b else 0.0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runs", type=int, default=5)
    parser.add_argument("--json-out", default="")
    parser.add_argument("--skip-frames", action="store_true")
    args = parser.parse_args(argv)

    tmp_root = Path(tempfile.mkdtemp(prefix="pango-final-bench-"))
    baseline_dir = tmp_root / "baseline"
    baseline_dir.mkdir(parents=True)
    home = tmp_root / "home"
    home.mkdir(parents=True)
    try:
        archive = subprocess.run(["git", "archive", "HEAD"], cwd=str(ROOT), capture_output=True, check=True)
        tar_path = tmp_root / "baseline.tar"
        tar_path.write_bytes(archive.stdout)
        subprocess.run(["tar", "-xf", str(tar_path), "-C", str(baseline_dir)], check=True)
        # Copy the shared driver into both trees (public APIs only).
        for tree in (baseline_dir, ROOT):
            dest = tree / "tools" / "final_bench_driver.gd"
            if dest.resolve() != DRIVER_SRC.resolve():
                shutil.copy2(DRIVER_SRC, dest)
        # warmup import of baseline tree
        env = dict(os.environ)
        env["HOME"] = str(home)
        env["XDG_CONFIG_HOME"] = str(home / ".config")
        subprocess.run(["godot", "--headless", "--path", str(baseline_dir), "--import"],
                       cwd=str(baseline_dir), env=env, capture_output=True, text=True, timeout=300, check=True)
        shutil.copy2(DRIVER_SRC, baseline_dir / "tools" / "final_bench_driver.gd")

        total_ticks = 2400 + 7200
        inputs = make_inputs(424242, total_ticks)
        inputs_path = tmp_root / "inputs.json"
        inputs_path.write_text(json.dumps(inputs), encoding="utf-8")

        rounds = [1, 14]
        baseline_runs: dict[int, list[dict]] = {r: [] for r in rounds}
        candidate_runs: dict[int, list[dict]] = {r: [] for r in rounds}
        for rep in range(args.runs):
            order = [("baseline", baseline_dir), ("candidate", ROOT)]
            if rep % 2 == 1:
                order.reverse()
            # Interleave A B B A across reps by alternating start order.
            for label, tree in order:
                for rn in rounds:
                    started = time.time()
                    result = bench_round(tree, rn, inputs_path, home)
                    result["wall_s"] = round(time.time() - started, 2)
                    (baseline_runs if label == "baseline" else candidate_runs)[rn].append(result)
                    print(f"rep{rep} {label} round{rn}: mean={result['per_tick_us']['mean']:.1f}us p95={result['per_tick_us']['p95']:.1f}us ticks={result['ticks']}")

        summary_rounds: dict[str, dict] = {}
        acceptance = True
        for rn in rounds:
            def agg(runs: list[dict]) -> dict:
                means = [r["per_tick_us"]["mean"] for r in runs]
                p95s = [r["per_tick_us"]["p95"] for r in runs]
                return {"mean_us": statistics.median(means), "p95_us": statistics.median(p95s),
                        "ticks_ok": all(r["ticks"] >= total_ticks for r in runs)}
            b = agg(baseline_runs[rn])
            c = agg(candidate_runs[rn])
            entry = {
                "baseline": b, "candidate": c,
                "mean_ratio": ratio(c["mean_us"], b["mean_us"]),
                "p95_ratio": ratio(c["p95_us"], b["p95_us"]),
            }
            summary_rounds[str(rn)] = entry
            if not (b["ticks_ok"] and c["ticks_ok"]):
                acceptance = False
            if entry["mean_ratio"] > 1.0 or entry["p95_ratio"] > 1.0:
                acceptance = False

        frames_summary = None
        if not args.skip_frames:
            fb = bench_frames(baseline_dir, 1, home)
            fc = bench_frames(ROOT, 1, home)
            frames_summary = {"baseline": fb, "candidate": fc, "mean_ratio": ratio(fc["mean_ms"], fb["mean_ms"])}
            if frames_summary["mean_ratio"] > 1.0:
                acceptance = False

        policy_path = ROOT / "tools" / "golden" / "performance_policy.json"
        policy_rules = {}
        if policy_path.exists():
            policy_rules = (json.loads(policy_path.read_text(encoding="utf-8")) or {}).get("rules", {}) or {}
        summary = {
            "acceptance_ok": bool(acceptance),
            "baseline_commit": subprocess.run(["git", "rev-parse", "HEAD"], cwd=str(ROOT), capture_output=True, text=True).stdout.strip(),
            "rounds": summary_rounds,
            "frames": frames_summary,
            "runs_per_round": args.runs,
            "performance_policy_rules_summary": {k: policy_rules.get(k) for k in sorted(policy_rules) if isinstance(policy_rules.get(k), (int, float, bool))},
        }
        if args.json_out:
            Path(args.json_out).write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(summary, indent=2))
        return 0 if acceptance else 1
    finally:
        shutil.rmtree(tmp_root, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())

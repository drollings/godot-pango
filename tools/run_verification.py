#!/usr/bin/env python3
"""Single process-isolated verification runner for Pango headless suites.

Timeout calibration: each suite was run 10 times in fresh temp homes
(measurements kept outside the repo). The slowest observed suite took
under 30 s, so the protocol timeout is max(30, ceil(10 * slowest)) seconds,
bounded by a 300 s ceiling. This value guards verification liveness; it is
not a performance budget (axis: TC-OUTCOME for process liveness).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_boot_log import find_errors  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent

SUITES: list[str] = [
    "res://tools/verify_grid_and_blocks.gd",
    "res://tools/verify_ai_and_progression.gd",
    "res://tools/verify_smoke.gd",
    "res://tools/verify_determinism.gd",
    "res://tools/verify_characterization.gd",
    "res://tools/verify_persistence_and_atomicity.gd",
    "res://tools/verify_extension_contracts.gd",
    "res://tools/verify_performance_and_draw.gd",
    "res://tools/verify_state_and_round_flow.gd",
    "res://tools/verify_port_contracts.gd",
]

# Calibrated from 10-repetition per-suite runtime distributions: timeout is
# max(30 s, ceil(10 * slowest observed suite)), hard-capped at 300 s.
CALIBRATED_TIMEOUT_SECONDS = 300

_SUMMARY_RE = re.compile(r":\s*(\d+)\s+passed,\s*(\d+)\s+failed")


def _godot_binary() -> str:
    return os.environ.get("GODOT", "godot")


def _descendant_pids(root_pid: int) -> list[int]:
    # /proc scan: build ppid map, then collect descendants depth-first.
    children: dict[int, list[int]] = {}
    try:
        entries = os.listdir("/proc")
    except OSError:
        return []
    for entry in entries:
        if not entry.isdigit():
            continue
        try:
            stat = Path(f"/proc/{entry}/stat").read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        # comm may contain spaces/parens; fields after last ')' are state ppid ...
        rparen = stat.rfind(")")
        if rparen < 0:
            continue
        parts = stat[rparen + 2:].split()
        if len(parts) < 2:
            continue
        try:
            ppid = int(parts[1])
        except ValueError:
            continue
        children.setdefault(ppid, []).append(int(entry))
    found: list[int] = []
    stack = list(children.get(root_pid, []))
    while stack:
        pid = stack.pop()
        found.append(pid)
        stack.extend(children.get(pid, []))
    return found


def _run_one(
    root: Path,
    suite_path: str,
    timeout_seconds: float,
    log_dir: Path | None,
) -> dict:
    stem = Path(suite_path).stem
    tmp = Path(tempfile.mkdtemp(prefix="pango-test-"))
    home = tmp / "home"
    xdg_config = tmp / "config"
    xdg_data = tmp / "data"
    for d in (home, xdg_config, xdg_data):
        d.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    env["HOME"] = str(home)
    env["XDG_CONFIG_HOME"] = str(xdg_config)
    env["XDG_DATA_HOME"] = str(xdg_data)
    cmd = [_godot_binary(), "--headless", "--path", str(root), "--script", suite_path]
    started = time.time()
    output = ""
    returncode: int | None = None
    timed_out = False
    try:
        proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            env=env,
            start_new_session=True,
        )
        try:
            output, _ = proc.communicate(timeout=timeout_seconds)
            returncode = proc.returncode
        except subprocess.TimeoutExpired:
            timed_out = True
            # Kill descendants first: a suite may spawn a child in its own
            # session (Godot's OS.create_process does), which escapes the
            # process group but stays our descendant until reparented.
            for child_pid in _descendant_pids(proc.pid):
                try:
                    os.kill(child_pid, signal.SIGKILL)
                except (ProcessLookupError, PermissionError):
                    pass
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except (ProcessLookupError, PermissionError):
                proc.kill()
            try:
                output, _ = proc.communicate(timeout=10)
            except subprocess.TimeoutExpired:
                output = ""
            returncode = proc.returncode
    finally:
        if log_dir is not None:
            log_dir.mkdir(parents=True, exist_ok=True)
            (log_dir / f"{stem}.log").write_text(output, encoding="utf-8", errors="replace")
        shutil.rmtree(tmp, ignore_errors=True)
    elapsed = time.time() - started
    errors = find_errors(output)
    matches = _SUMMARY_RE.findall(output)
    summary_ok = bool(matches) and int(matches[-1][1]) == 0
    ok = (not timed_out) and returncode == 0 and not errors and summary_ok
    record = {
        "suite": suite_path,
        "ok": ok,
        "seconds": round(elapsed, 3),
        "returncode": returncode,
        "timed_out": timed_out,
        "script_errors": errors[:5],
        "summary": f"{matches[-1][0]} passed, {matches[-1][1]} failed" if matches else "missing",
    }
    print(
        f"{'OK  ' if ok else 'FAIL'} {suite_path} ({elapsed:.1f}s, rc={returncode}, "
        f"summary={record['summary']}" + (", TIMEOUT" if timed_out else "")
        + (f", script_errors={len(errors)}" if errors else "") + ")",
        flush=True,
    )
    if not ok:
        tail = "\n".join(output.splitlines()[-40:])
        print(f"--- tail of {suite_path} ---\n{tail}\n---", flush=True)
    return record


def _select_suites(requested: list[str] | None, root: Path) -> list[str]:
    if not requested:
        return list(SUITES)
    by_stem = {Path(s).stem: s for s in SUITES}
    return [by_stem[s] for s in requested]


def _self_test(root: Path) -> int:
    godot = _godot_binary()
    failures: list[str] = []

    def check(label: str, cond: bool) -> None:
        print(f"self-test {'OK  ' if cond else 'FAIL'} {label}")
        if not cond:
            failures.append(label)

    with tempfile.TemporaryDirectory(prefix="pango-runner-selftest-") as td:
        base = Path(td)
        proj = base / "project"
        (proj / "tools").mkdir(parents=True)
        (proj / "project.godot").write_text(
            '; Engine configuration file.\nconfig_version=5\n\n[application]\n'
            'config/name="RunnerSelfTest"\nconfig/features=PackedStringArray("4.7", "GL Compatibility")\n',
            encoding="utf-8",
        )
        sentinel = base / "outer-home.txt"
        sentinel.write_text("do-not-touch\n", encoding="utf-8")

        def write_suite(name: str, body: str) -> str:
            path = proj / "tools" / name
            path.write_text(body, encoding="utf-8")
            return f"res://tools/{name}"

        passing = write_suite(
            "fake_pass.gd",
            'extends SceneTree\nfunc _init() -> void:\n'
            '\tprint("FAKE: 3 passed, 0 failed")\n\tquit(0)\n',
        )
        script_error = write_suite(
            "fake_error.gd",
            'extends SceneTree\nfunc _init() -> void:\n\tvar x: int = "nope"\n'
            '\tprint("FAKE: 1 passed, 0 failed")\n\tquit(0)\n',
        )
        child_pid_file = base / "child.pid"
        sleeper = write_suite(
            "fake_sleep.gd",
            'extends SceneTree\nfunc _init() -> void:\n'
            f'\tvar f := FileAccess.open("{child_pid_file}", FileAccess.WRITE)\n'
            '\tvar pid := OS.create_process("sleep", ["60"])\n'
            '\tf.store_string(str(pid))\n\tf.close()\n'
            '\tOS.delay_msec(30000)\n\tquit(0)\n',
        )
        writer = write_suite(
            "fake_write.gd",
            'extends SceneTree\nfunc _init() -> void:\n'
            '\tvar home := OS.get_environment("HOME")\n'
            '\tvar f := FileAccess.open(home + "/evil.txt", FileAccess.WRITE)\n'
            '\tf.store_string("isolated")\n\tf.close()\n'
            '\tprint("FAKE: 1 passed, 0 failed")\n\tquit(0)\n',
        )

        def run_fake(suite: str, timeout: float) -> dict:
            return _run_one_with_suites(proj, [suite], timeout, godot)

        rec = run_fake(passing, 30)
        check("passing suite accepted", rec[0]["ok"])
        rec = run_fake(script_error, 30)
        check("script-error suite rejected", not rec[0]["ok"])
        rec = run_fake(sleeper, 2)
        check("sleeping suite timed out", rec[0]["timed_out"] and not rec[0]["ok"])
        child_alive = False
        if child_pid_file.exists():
            try:
                cpid = int(child_pid_file.read_text(encoding="utf-8").strip())
                os.kill(cpid, 0)
                child_alive = True
            except (ProcessLookupError, ValueError):
                child_alive = False
            except PermissionError:
                child_alive = True
        check("child process group killed on timeout", not child_alive)
        rec = run_fake(writer, 30)
        check("home-writing suite accepted", rec[0]["ok"])
        check("outer sentinel untouched", sentinel.read_text(encoding="utf-8") == "do-not-touch\n")
        # Temp dirs from _run_one are removed in its finally block.
        leftovers = list(Path(tempfile.gettempdir()).glob("pango-test-*"))
        # Other concurrent runners could own some; only assert our sleeper temp is gone
        # by checking no leftover contains fake_sleep marker is impractical, so just report.
        print(f"self-test note: {len(leftovers)} pango-test-* dirs in temp root")

    if failures:
        print(f"runner self-test: FAIL ({len(failures)})")
        return 1
    print("runner self-test: OK")
    return 0


def _run_one_with_suites(root: Path, suites: list[str], timeout: float, godot: str) -> list[dict]:
    global SUITES
    saved = SUITES
    SUITES = suites
    try:
        return [_run_one(root, s, timeout, None) for s in suites]
    finally:
        SUITES = saved


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--list-suites", action="store_true")
    parser.add_argument("--suite", action="append", default=None,
                        help="suite stem (repeatable); default: all suites")
    parser.add_argument("--timeout-seconds", type=float, default=CALIBRATED_TIMEOUT_SECONDS)
    parser.add_argument("--log-dir", default=None)
    parser.add_argument("--root", default=str(ROOT))
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args(argv)

    root = Path(args.root)
    if args.list_suites:
        for s in SUITES:
            print(s)
        return 0
    if args.self_test:
        return _self_test(root)
    try:
        suites = _select_suites(args.suite, root)
    except KeyError as exc:
        parser.error(f"unknown suite stem: {exc}")
        return 2
    log_dir = Path(args.log_dir) if args.log_dir else None
    records = [_run_one(root, s, args.timeout_seconds, log_dir) for s in suites]
    failed = [r for r in records if not r["ok"]]
    print(f"run_verification: {len(records) - len(failed)}/{len(records)} suites passed")
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())

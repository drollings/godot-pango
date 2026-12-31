#!/usr/bin/env python3
"""Quality, architecture, and calibrated performance gate runner.

Exact outcome checks (startup errors, architecture invariants, deterministic
operation counters) are always blocking. Producer-confidence heuristics
(dynamic-access lint, size/complexity metrics, duplication) and noisy wall-clock
budgets are calibrated against labeled controls and known-bad fixtures before
they can block. Run modes:
  report     print diagnostics (never fails on heuristics)
  calibrate  regenerate tools/golden/quality_gate_calibration.json and verify
  lint       run exact gates and calibrated blocking gates
  verify     re-check an existing calibration report
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOLS = ROOT / "tools"
SCRIPTS = ROOT / "scripts"
FIXTURES = TOOLS / "quality_fixtures"
CALIBRATION_PATH = TOOLS / "golden" / "quality_gate_calibration.json"

sys.path.insert(0, str(TOOLS))
import check_boundaries  # noqa: E402
import check_boot_log  # noqa: E402

SCHEMA_VERSION = 1
CHECKER_PATH = Path(__file__).resolve()

THRESHOLDS = {
    "file_length": 900,
    "function_length": 260,
    "complexity": 120,
    "duplication_window": 10,
    "duplication_max_windows": 3,
    "baseline_profile_runs": 5,
    "regression_profile_runs": 3,
    "wall_clock_min_threshold_us": 100.0,
}

DUPLICATION_EXCLUSIONS = {
    "game_config.gd": "compatibility facade forwarding tuning/palette/drawing aliases and delegates",
    "grid_board.gd": "grid lifecycle facade forwarding public board/system APIs",
    "grid/game_system_base.gd": "shared typed state forwarding properties and system wrappers",
    "grid/board_event_bus.gd": "board event signal declarations mirror GridBoard compatibility signals",
    "entities/player.gd": "shared GridMover/view/service public property forwarding wrappers",
    "entities/enemy.gd": "shared GridMover/view/service public property forwarding wrappers",
}

FORWARDING_LINES_IGNORED = {
    "var services: GameServices = null",
    "func configure_services(p_services: GameServices) -> void:",
    "services = p_services",
    "func _get_services() -> GameServices:",
    "if services == null:",
    "services = GameServices.from_tree()",
    "return services",
    "func _play_sfx(event_name: String, overrides: Dictionary = {}) -> void:",
    "if services != null:",
    "services.play_sfx_named(event_name, overrides)",
    "func _request_shake(intensity: float) -> void:",
    "services.request_shake(intensity)",
    "settings = null",
    "func _get_settings() -> SettingsController:",
    "if settings == null:",
    "settings = SettingsController.new(_get_services())",
    "return settings",
}

UNTYPED_BOARD_SCOPE = {
    "grid_navigation.gd",
    "grid_rules.gd",
    "grid_spawning.gd",
    "grid_presentation.gd",
}


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def files_sha256(paths: list[Path]) -> str:
    h = hashlib.sha256()
    for path in sorted(paths):
        h.update(path.relative_to(ROOT).as_posix().encode("utf-8"))
        h.update(b"\0")
        h.update(path.read_bytes())
        h.update(b"\0")
    return h.hexdigest()


def checker_fingerprint() -> str:
    payload = {
        "checker_sha256": sha256_file(CHECKER_PATH),
        "boundaries_sha256": sha256_file(TOOLS / "check_boundaries.py"),
        "boot_log_sha256": sha256_file(TOOLS / "check_boot_log.py"),
        "thresholds": THRESHOLDS,
        "duplication_exclusions": DUPLICATION_EXCLUSIONS,
        "forwarding_lines_ignored": sorted(FORWARDING_LINES_IGNORED),
    }
    fixture_files = [p for p in sorted(FIXTURES.rglob("*")) if p.is_file()]
    payload["fixtures_sha256"] = files_sha256(fixture_files)
    return sha256_text(json.dumps(payload, sort_keys=True))


def godot_binary() -> str | None:
    return os.environ.get("GODOT") or shutil.which("godot")


def parse_functions(rel: str, text: str) -> list[dict]:
    lines = text.splitlines()
    out: list[dict] = []
    i = 0
    while i < len(lines):
        match = re.match(r"^(\s*)(?:static\s+)?func\s+([A-Za-z_]\w*)", lines[i])
        if not match:
            i += 1
            continue
        indent = len(match.group(1).expandtabs(4))
        name = match.group(2)
        j = i + 1
        while j < len(lines):
            raw = lines[j]
            if not raw.strip() or raw.lstrip().startswith("#"):
                j += 1
                continue
            lead = raw[: len(raw) - len(raw.lstrip())]
            ind = len(lead.expandtabs(4))
            stripped = raw.lstrip()
            if ind <= indent and not stripped.startswith((")", "]", "}")):
                break
            j += 1
        body = "\n".join(lines[i:j])
        clean = check_boundaries.strip_comments_and_strings(body)
        complexity = 1 + len(re.findall(r"\b(if|elif|for|while|match|and|or)\b", clean))
        out.append({
            "path": rel,
            "name": name,
            "line": i + 1,
            "length": j - i,
            "complexity": complexity,
        })
        i = j
    return out


def normalize_lines(text: str) -> list[str]:
    out: list[str] = []
    for line in text.splitlines():
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        s = re.sub(r'"(?:\\.|[^"\\])*"', '""', s)
        s = re.sub(r"'(?:\\.|[^'\\])*'", "''", s)
        s = re.sub(r"#.*$", "", s)
        s = re.sub(r"\s+", " ", s).strip()
        if len(s) < 4 or s in FORWARDING_LINES_IGNORED:
            continue
        out.append(s)
    return out


def duplication_windows(entries: list[tuple[str, str]], apply_exclusions: bool) -> list[dict]:
    window = int(THRESHOLDS["duplication_window"])
    table: dict[tuple[str, ...], list[tuple[str, int]]] = {}
    for rel, text in entries:
        if apply_exclusions and rel in DUPLICATION_EXCLUSIONS:
            continue
        lines = normalize_lines(text)
        for idx in range(len(lines) - window + 1):
            key = tuple(lines[idx:idx + window])
            table.setdefault(key, []).append((rel, idx + 1))
    duplicates: list[dict] = []
    for key, locations in table.items():
        if len({rel for rel, _ in locations}) > 1:
            duplicates.append({
                "first_line": key[0],
                "occurrences": [f"{rel}:{line}" for rel, line in locations[:6]],
                "count": len(locations),
            })
    return duplicates


def untyped_board_hits(rel: str, text: str, scope_only: bool = True) -> list[str]:
    if scope_only and not (rel.startswith("grid/") or rel in UNTYPED_BOARD_SCOPE):
        return []
    clean = check_boundaries.strip_comments_and_strings(text)
    hits: list[str] = []
    for lineno, line in enumerate(clean.splitlines(), 1):
        if re.search(r"\bvar\s+board\s*=\s*null\b", line) or re.search(r"\bvar\s+board\s*=", line):
            hits.append(f"{rel}:{lineno}:{line.strip()}")
    return hits


def missing_reference_hits(rel: str, text: str) -> list[str]:
    hits: list[str] = []
    for match in re.finditer(r'(?:preload|load)\(\s*"res://([^"]+)"\s*\)', text):
        target = ROOT / match.group(1)
        if not target.exists():
            hits.append(f"{rel}: missing res://{match.group(1)}")
    return hits


def missing_uid_paths(paths: list[Path]) -> list[Path]:
    return [path for path in paths if not Path(str(path) + ".uid").exists()]


def layout_problem(text: str) -> str:
    rows = [line.strip() for line in text.splitlines() if line.strip()]
    if len(rows) < 3:
        return "layout has fewer than 3 rows"
    width = len(rows[0])
    if width < 3 or any(len(r) != width for r in rows):
        return "layout rows are not rectangular"
    if any(ch != "#" for ch in rows[0]) or any(ch != "#" for ch in rows[-1]):
        return "top/bottom border is not solid WALL"
    if any(r[0] != "#" or r[-1] != "#" for r in rows):
        return "left/right border is not solid WALL"
    player_count = sum(r.count("P") for r in rows)
    if player_count != 1:
        return f"layout must contain exactly one player spawn P (found {player_count})"
    open_chars = set(".PEH")
    for y in range(len(rows) - 1):
        for x in range(width - 1):
            quad = [rows[y][x], rows[y][x + 1], rows[y + 1][x], rows[y + 1][x + 1]]
            if all(ch in open_chars for ch in quad):
                return f"layout has a 2x2 open plaza at ({x},{y})"
    return ""


def config_problem(path: Path) -> str:
    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:  # noqa: BLE001
        return f"invalid JSON: {exc}"
    if not isinstance(payload, dict):
        return "config payload is not an object"
    version = int(payload.get("version", 1))
    if version > 1:
        return f"future config schema version {version} > 1"
    return ""


def boot_fixture_problem(path: Path) -> str:
    hits = check_boot_log.find_errors(path.read_text(encoding="utf-8", errors="replace"))
    return hits[0] if hits else ""


def production_sources() -> list[tuple[str, Path]]:
    out: list[tuple[str, Path]] = []
    for path in sorted(SCRIPTS.rglob("*.gd")):
        rel = path.relative_to(SCRIPTS).as_posix()
        out.append((rel, path))
    return out


def analyze_production_tree() -> dict:
    entries = [(rel, path.read_text(encoding="utf-8")) for rel, path in production_sources()]
    file_findings: list[dict] = []
    function_findings: list[dict] = []
    complexity_findings: list[dict] = []
    dynamic_hits: list[str] = []
    total_dynamic = 0
    allowed_dynamic = 0
    bare_hits: list[str] = []
    board_hits: list[str] = []
    ref_hits: list[str] = []
    uid_missing: list[str] = []
    funcs_all: list[dict] = []
    for rel, text in entries:
        lines = len(text.splitlines())
        if lines > THRESHOLDS["file_length"]:
            file_findings.append({"path": rel, "lines": lines})
        funcs = parse_functions(rel, text)
        funcs_all.extend(funcs)
        for fn in funcs:
            if fn["length"] > THRESHOLDS["function_length"]:
                function_findings.append(fn)
            if fn["complexity"] > THRESHOLDS["complexity"]:
                complexity_findings.append(fn)
        dyn, bare = check_boundaries.scan_text(rel, text)
        total_dynamic += len(dyn)
        for hit in dyn:
            if hit[0] in check_boundaries.ALLOWLIST_DYNAMIC:
                allowed_dynamic += 1
            else:
                dynamic_hits.append(f"scripts/{hit[0]}:{hit[1]}:.{hit[2]}()")
        for hit in bare:
            bare_hits.append(f"scripts/{hit[0]}:{hit[1]}:{hit[2]}")
        board_hits.extend(untyped_board_hits(rel, text, scope_only=True))
        ref_hits.extend(missing_reference_hits(rel, text))
    for path in missing_uid_paths(sorted(list(SCRIPTS.rglob("*.gd")) + list(TOOLS.rglob("*.gd")))):
        uid_missing.append(path.relative_to(ROOT).as_posix())
    duplication = duplication_windows(entries, apply_exclusions=True)

    # Config schema sanity and golden layout corpus checks.
    config_findings: list[str] = []
    persistence_text = (SCRIPTS / "game_config_persistence.gd").read_text(encoding="utf-8")
    if not re.search(r"const\s+SCHEMA_VERSION\s*:?=\s*1\b", persistence_text):
        config_findings.append("GameConfigPersistence.SCHEMA_VERSION is not 1")
    layout_findings: list[str] = []
    layouts_path = TOOLS / "golden" / "layouts.json"
    if layouts_path.exists():
        try:
            layouts = json.loads(layouts_path.read_text(encoding="utf-8"))
            for key, value in sorted(layouts.items()):
                problem = layout_problem(str(value))
                if problem:
                    layout_findings.append(f"layouts.json:{key}: {problem}")
        except Exception as exc:  # noqa: BLE001
            layout_findings.append(f"layouts.json parse error: {exc}")
    else:
        layout_findings.append("tools/golden/layouts.json is missing")

   # Git tracking is exact in CI, advisory in a dirty local working tree.
    untracked: list[str] = []
    untracked_skipped = False
    try:
        tracked = subprocess.run(
            ["git", "ls-files", "-z"],
            cwd=ROOT,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=False,
        )
        if tracked.returncode == 0:
            tracked_set = {p for p in tracked.stdout.decode("utf-8").split("\0") if p}
            for rel, path in production_sources():
                if path.relative_to(ROOT).as_posix() not in tracked_set:
                    untracked.append(path.relative_to(ROOT).as_posix())
        else:
            untracked_skipped = True
    except Exception:  # noqa: BLE001
        untracked_skipped = True
    untracked_enforced = bool(os.environ.get("CI"))
    boot = run_boot_log_check()

    findings = {
        "boot_log": {"fired": bool(boot["fired"]), "details": boot.get("hits", []), "skipped": boot.get("skipped", False)},
        "dynamic_access": {
            "fired": bool(dynamic_hits),
            "details": dynamic_hits,
            "total_calls": total_dynamic,
            "allowlisted_calls": allowed_dynamic,
        },
        "file_length": {
            "fired": bool(file_findings),
            "details": file_findings,
            "max_file_lines": max((len(text.splitlines()) for _, text in entries), default=0),
        },
        "function_length": {
            "fired": bool(function_findings),
            "details": function_findings,
            "max_function_lines": max((fn["length"] for fn in funcs_all), default=0),
        },
        "complexity": {
            "fired": bool(complexity_findings),
            "details": complexity_findings,
            "max_complexity": max((fn["complexity"] for fn in funcs_all), default=0),
        },
        "duplication": {
            "fired": len(duplication) > int(THRESHOLDS["duplication_max_windows"]),
            "details": duplication[:10],
            "duplicate_windows": len(duplication),
        },
        "architecture_autoloads": {"fired": bool(bare_hits), "details": bare_hits},
        "architecture_untyped_board": {"fired": bool(board_hits), "details": board_hits},
        "architecture_missing_references": {"fired": bool(ref_hits), "details": ref_hits},
        "architecture_uid_sidecars": {"fired": bool(uid_missing), "details": uid_missing},
        "architecture_untracked_gd": {
            "fired": bool(untracked) if untracked_enforced else False,
            "details": untracked,
            "skipped": untracked_skipped,
            "enforced": untracked_enforced,
        },
        "config_safety": {"fired": bool(config_findings), "details": config_findings},
        "layout_safety": {"fired": bool(layout_findings), "details": layout_findings},
    }
    return {
        "findings": findings,
        "dynamic_allowlist": sorted(check_boundaries.ALLOWLIST_DYNAMIC.keys()),
        "duplication_exclusions": sorted(DUPLICATION_EXCLUSIONS.keys()),
        "source_count": len(entries),
        "function_count": len(funcs_all),
    }


def run_boot_log_check() -> dict:
    godot = godot_binary()
    if not godot:
        return {"fired": False, "hits": [], "skipped": True}
    try:
        proc = subprocess.run(
            [godot, "--headless", "--path", str(ROOT), "--quit-after", "2"],
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=20,
            check=False,
        )
    except Exception as exc:  # noqa: BLE001
        return {"fired": True, "hits": [f"boot failed to run: {exc}"], "skipped": False}
    hits = check_boot_log.find_errors(proc.stdout)
    return {"fired": bool(hits) or proc.returncode != 0, "hits": hits, "skipped": False}


def run_godot_script(script_arg: str, timeout: int = 180) -> tuple[str, str]:
    godot = godot_binary()
    if not godot:
        return "", "godot binary not found"
    try:
        proc = subprocess.run(
            [godot, "--headless", "--path", str(ROOT), "--script", script_arg],
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=timeout,
            check=False,
        )
    except Exception as exc:  # noqa: BLE001
        return "", str(exc)
    if proc.returncode != 0:
        return proc.stdout, f"exit {proc.returncode}"
    return proc.stdout, ""


def parse_profile_scenarios(output: str) -> dict:
    pattern = re.compile(
        r"^(\w+)\s+ticks=(\d+)\s+us_per_tick=([\d.]+)\s+total_us=(\d+)\s+"
        r"bfs_recomputes=(\d+)\s+resolution_scans=(\d+)\s+full_enemy_scans=(\d+)\s+"
        r"full_block_scans=(\d+)\s+active_blocks=(\d+)\s+blocks=(\d+)\s+diamonds=(\d+)\s+timing_samples=(\d+)"
    )
    scenarios: dict[str, dict] = {}
    for line in output.splitlines():
        match = pattern.match(line.strip())
        if not match:
            continue
        name = match.group(1)
        scenarios[name] = {
            "ticks": int(match.group(2)),
            "us_per_tick": float(match.group(3)),
            "total_us": int(match.group(4)),
            "bfs_recomputes": int(match.group(5)),
            "resolution_scans": int(match.group(6)),
            "full_enemy_scans": int(match.group(7)),
            "full_block_scans": int(match.group(8)),
            "active_blocks": int(match.group(9)),
            "blocks": int(match.group(10)),
            "diamonds": int(match.group(11)),
            "timing_samples": int(match.group(12)),
        }
    return scenarios


def parse_profile_ticks(output: str) -> float | None:
    match = re.search(r"us_per_tick=([0-9.]+)", output)
    return float(match.group(1)) if match else None


def run_deterministic_counters() -> dict:
    output, err = run_godot_script("res://tools/profile_scenarios.gd", timeout=120)
    scenarios = parse_profile_scenarios(output)
    noop = scenarios.get("noop_idle", {})
    round1 = scenarios.get("round1_idle", {})
    noop_ok = bool(noop) and noop["bfs_recomputes"] == 0 and noop["resolution_scans"] == 0 and noop["full_enemy_scans"] == 0 and noop["full_block_scans"] == 0
    round1_ok = bool(round1) and round1["resolution_scans"] == 0 and round1["full_enemy_scans"] == 0 and round1["full_block_scans"] == 0
    fire = not (noop_ok and round1_ok)
    return {
        "fired": fire,
        "error": err,
        "scenarios": scenarios,
        "noop_idle_ok": noop_ok,
        "round1_idle_scan_ok": round1_ok,
    }


def run_performance_calibration() -> dict:
    baseline_runs: list[float] = []
    errors: list[str] = []
    for _ in range(int(THRESHOLDS["baseline_profile_runs"])):
        output, err = run_godot_script("res://tools/profile_ticks.gd", timeout=120)
        value = parse_profile_ticks(output)
        if value is None:
            errors.append(f"baseline profile failed: {err or output[-200:]}")
        else:
            baseline_runs.append(value)
    fixture_runs: list[float] = []
    fixture_src = FIXTURES / "slow_regression.gd.txt"
    if fixture_src.exists():
        with tempfile.TemporaryDirectory(prefix="pango-slow-fixture-") as tmp:
            script_path = Path(tmp) / "slow_regression.gd"
            script_path.write_text(fixture_src.read_text(encoding="utf-8"), encoding="utf-8")
            for _ in range(int(THRESHOLDS["regression_profile_runs"])):
                output, err = run_godot_script(str(script_path), timeout=120)
                value = parse_profile_ticks(output)
                if value is None:
                    errors.append(f"regression fixture failed: {err or output[-200:]}")
                else:
                    fixture_runs.append(value)
    else:
        errors.append("slow regression fixture missing")
    if baseline_runs:
        sorted_base = sorted(baseline_runs)
        median = statistics.median(baseline_runs)
        p95_index = max(0, min(len(sorted_base) - 1, int(math.ceil(0.95 * len(sorted_base))) - 1))
        p95 = sorted_base[p95_index]
        max_base = sorted_base[-1]
        threshold = max(
            float(THRESHOLDS["wall_clock_min_threshold_us"]),
            round(p95 * 2.0, 2),
            round(max_base * 1.25, 2),
        )
    else:
        median = p95 = max_base = threshold = 0.0
    false_positives = [v for v in baseline_runs if v > threshold]
    false_positive_rate = float(len(false_positives)) / float(max(1, len(baseline_runs)))
    detected = [v for v in fixture_runs if v > threshold]
    detection_rate = float(len(detected)) / float(max(1, len(fixture_runs)))
    calibrated_ok = (
        not errors
        and len(baseline_runs) >= 3
        and len(fixture_runs) >= 2
        and false_positive_rate <= 0.2
        and detection_rate >= 0.8
    )
    return {
        "baseline_runs_us_per_tick": baseline_runs,
        "baseline_median_us_per_tick": median,
        "baseline_p95_us_per_tick": p95,
        "baseline_max_us_per_tick": max_base,
        "threshold_us_per_tick": threshold,
        "regression_fixture_runs_us_per_tick": fixture_runs,
        "control_false_positive_rate": false_positive_rate,
        "regression_detection_rate": detection_rate,
        "calibrated_ok": calibrated_ok,
        "blocking": False,
        "advisory_reason": "Wall-clock measurements vary with host load; kept advisory/report-only after calibration.",
        "errors": errors,
        "deterministic_counters": run_deterministic_counters(),
    }


def gameplay_calibration_status() -> dict:
    path = TOOLS / "golden" / "calibration_report.json"
    out = {"path": "tools/golden/calibration_report.json", "exists": path.exists(), "ok": False}
    if not path.exists():
        return out
    try:
        report = json.loads(path.read_text(encoding="utf-8"))
        cg = report.get("control_group", {})
        chew = report.get("chew_saving", {})
        out.update({
            "control_group_ok": bool(cg.get("ok", False)),
            "must_not_fire_control_ok": bool(chew.get("must_not_fire_control_ok", False)),
            "chew_precision": chew.get("precision"),
            "chew_recall": chew.get("recall"),
            "ok": bool(cg.get("ok", False)) and bool(chew.get("must_not_fire_control_ok", False)),
        })
    except Exception as exc:  # noqa: BLE001
        out["error"] = str(exc)
    return out


def calibration_cases(prod: dict) -> tuple[list[dict], list[dict]]:
    controls: list[dict] = []
    known_bad: list[dict] = []
    pf = prod["findings"]
    for check_id in [
        "boot_log", "dynamic_access", "file_length", "function_length", "complexity",
        "duplication", "architecture_autoloads", "architecture_untyped_board",
        "architecture_missing_references", "architecture_uid_sidecars",
        "config_safety", "layout_safety",
    ]:
        controls.append({
            "name": f"production_tree:{check_id}",
            "check": check_id,
            "expected_fire": False,
            "fired": bool(pf[check_id]["fired"]),
        })
    # Approved small modules must not fire producer-confidence heuristics.
    mini_rel = ["utils.gd", "sfx_catalog.gd", "ui_kit.gd", "game_config.gd", "action_catalog.gd"]
    mini_entries = []
    for rel in mini_rel:
        path = SCRIPTS / rel
        if path.exists():
            mini_entries.append((rel, path.read_text(encoding="utf-8")))
    mini_dynamic = []
    mini_bare = []
    mini_length = []
    mini_funcs = []
    mini_complex = []
    for rel, text in mini_entries:
        dyn, bare = check_boundaries.scan_text(rel, text)
        mini_dynamic.extend([h for h in dyn if h[0] not in check_boundaries.ALLOWLIST_DYNAMIC])
        mini_bare.extend(bare)
        if len(text.splitlines()) > THRESHOLDS["file_length"]:
            mini_length.append(rel)
        for fn in parse_functions(rel, text):
            if fn["length"] > THRESHOLDS["function_length"]:
                mini_funcs.append(fn)
            if fn["complexity"] > THRESHOLDS["complexity"]:
                mini_complex.append(fn)
    mini_dup = duplication_windows(mini_entries, apply_exclusions=True)
    mini_fired = {
        "dynamic_access": bool(mini_dynamic),
        "file_length": bool(mini_length),
        "function_length": bool(mini_funcs),
        "complexity": bool(mini_complex),
        "duplication": len(mini_dup) > int(THRESHOLDS["duplication_max_windows"]),
        "architecture_autoloads": bool(mini_bare),
    }
    for check_id, fired in mini_fired.items():
        controls.append({
            "name": f"approved_small_modules:{check_id}",
            "check": check_id,
            "expected_fire": False,
            "fired": fired,
        })

    # Control fixture cases.
    clean_boot = FIXTURES / "control" / "clean_boot.log.txt"
    if clean_boot.exists():
        controls.append({
            "name": "control_fixture:clean_boot_log",
            "check": "boot_log",
            "expected_fire": False,
            "fired": bool(boot_fixture_problem(clean_boot)),
        })
    valid_config = FIXTURES / "control" / "valid_config.json"
    if valid_config.exists():
        controls.append({
            "name": "control_fixture:valid_config",
            "check": "config_safety",
            "expected_fire": False,
            "fired": bool(config_problem(valid_config)),
        })
    valid_layout = FIXTURES / "control" / "valid_layout.txt"
    if valid_layout.exists():
        controls.append({
            "name": "control_fixture:valid_layout",
            "check": "layout_safety",
            "expected_fire": False,
            "fired": bool(layout_problem(valid_layout.read_text(encoding="utf-8"))),
        })

    # Known-bad fixtures must fire their corresponding checks.
    def add_bad(name: str, check_id: str, path: Path, fired: bool) -> None:
        known_bad.append({
            "name": name,
            "check": check_id,
            "expected_fire": True,
            "fired": bool(fired),
            "fixture": path.relative_to(ROOT).as_posix(),
        })

    dyn_fixture = FIXTURES / "known_bad" / "dynamic_access.gd.txt"
    if dyn_fixture.exists():
        text = dyn_fixture.read_text(encoding="utf-8")
        dyn_hits, _ = check_boundaries.scan_text("fixture/dynamic_access.gd", text)
        add_bad("known_bad:dynamic_access", "dynamic_access", dyn_fixture, bool([h for h in dyn_hits if h[0] not in check_boundaries.ALLOWLIST_DYNAMIC]))
    bare_fixture = FIXTURES / "known_bad" / "bare_autoload.gd.txt"
    if bare_fixture.exists():
        _, bare_hits = check_boundaries.scan_text("fixture/bare_autoload.gd", bare_fixture.read_text(encoding="utf-8"))
        add_bad("known_bad:bare_autoload", "architecture_autoloads", bare_fixture, bool(bare_hits))
    board_fixture = FIXTURES / "known_bad" / "untyped_board.gd.txt"
    if board_fixture.exists():
        add_bad("known_bad:untyped_board", "architecture_untyped_board", board_fixture, bool(untyped_board_hits("fixture/untyped_board.gd", board_fixture.read_text(encoding="utf-8"), scope_only=False)))
    ref_fixture = FIXTURES / "known_bad" / "missing_reference.gd.txt"
    if ref_fixture.exists():
        add_bad("known_bad:missing_reference", "architecture_missing_references", ref_fixture, bool(missing_reference_hits("fixture/missing_reference.gd", ref_fixture.read_text(encoding="utf-8"))))
    long_file = FIXTURES / "known_bad" / "long_file.gd.txt"
    if long_file.exists():
        add_bad("known_bad:long_file", "file_length", long_file, len(long_file.read_text(encoding="utf-8").splitlines()) > THRESHOLDS["file_length"])
    long_func = FIXTURES / "known_bad" / "long_function.gd.txt"
    if long_func.exists():
        funcs = parse_functions("fixture/long_function.gd", long_func.read_text(encoding="utf-8"))
        add_bad("known_bad:long_function", "function_length", long_func, any(fn["length"] > THRESHOLDS["function_length"] for fn in funcs))
    complex_fixture = FIXTURES / "known_bad" / "high_complexity.gd.txt"
    if complex_fixture.exists():
        funcs = parse_functions("fixture/high_complexity.gd", complex_fixture.read_text(encoding="utf-8"))
        add_bad("known_bad:high_complexity", "complexity", complex_fixture, any(fn["complexity"] > THRESHOLDS["complexity"] for fn in funcs))
    dup_a = FIXTURES / "known_bad" / "duplicate_a.gd.txt"
    dup_b = FIXTURES / "known_bad" / "duplicate_b.gd.txt"
    if dup_a.exists() and dup_b.exists():
        dup_entries = [
            ("fixture/duplicate_a.gd", dup_a.read_text(encoding="utf-8")),
            ("fixture/duplicate_b.gd", dup_b.read_text(encoding="utf-8")),
        ]
        dups = duplication_windows(dup_entries, apply_exclusions=False)
        add_bad("known_bad:duplicate_pair", "duplication", dup_a, len(dups) > int(THRESHOLDS["duplication_max_windows"]))
    future_config = FIXTURES / "known_bad" / "future_config.json"
    if future_config.exists():
        add_bad("known_bad:future_config", "config_safety", future_config, bool(config_problem(future_config)))
    bad_layout = FIXTURES / "known_bad" / "invalid_layout.txt"
    if bad_layout.exists():
        add_bad("known_bad:invalid_layout", "layout_safety", bad_layout, bool(layout_problem(bad_layout.read_text(encoding="utf-8"))))
    broken_boot = FIXTURES / "known_bad" / "broken_boot.log.txt"
    if broken_boot.exists():
        add_bad("known_bad:broken_boot_log", "boot_log", broken_boot, bool(boot_fixture_problem(broken_boot)))
    with tempfile.TemporaryDirectory(prefix="pango-uid-fixture-") as tmp:
        tmp_script = Path(tmp) / "missing_uid.gd"
        tmp_script.write_text("extends Node\n", encoding="utf-8")
        known_bad.append({
            "name": "known_bad:missing_uid_sidecar",
            "check": "architecture_uid_sidecars",
            "expected_fire": True,
            "fired": bool(missing_uid_paths([tmp_script])),
            "fixture": "generated:missing_uid.gd",
        })
    return controls, known_bad


def compute_check_metrics(cases: list[dict], check_id: str, axis: str, blocking: bool) -> dict:
    selected = [c for c in cases if c["check"] == check_id]
    tp = sum(1 for c in selected if c["expected_fire"] and c["fired"])
    fn = sum(1 for c in selected if c["expected_fire"] and not c["fired"])
    fp = sum(1 for c in selected if not c["expected_fire"] and c["fired"])
    tn = sum(1 for c in selected if not c["expected_fire"] and not c["fired"])
    precision = float(tp) / float(tp + fp) if (tp + fp) else 1.0
    recall = float(tp) / float(tp + fn) if (tp + fn) else 1.0
    fpr = float(fp) / float(tp + fp + tn) if (fp + tn) else 0.0
    control_count = fp + tn
    return {
        "axis": axis,
        "blocking": blocking,
        "tp": tp,
        "fp": fp,
        "tn": tn,
        "fn": fn,
        "precision": precision,
        "recall": recall,
        "false_positive_rate": float(fp) / float(max(1, control_count)),
        "controls_clean": fp == 0,
        "known_bad_detected": fn == 0 and tp > 0,
    }


def build_calibration_report(prod: dict) -> dict:
    controls, known_bad = calibration_cases(prod)
    perf = run_performance_calibration()
    gameplay = gameplay_calibration_status()
    all_cases = controls + known_bad
    check_specs = [
        ("boot_log", "task_correctness", True),
        ("dynamic_access", "producer_confidence", True),
        ("file_length", "producer_confidence", True),
        ("function_length", "producer_confidence", True),
        ("complexity", "producer_confidence", True),
        ("duplication", "producer_confidence", True),
        ("architecture_autoloads", "task_correctness", True),
        ("architecture_untyped_board", "task_correctness", True),
        ("architecture_missing_references", "task_correctness", True),
        ("architecture_uid_sidecars", "task_correctness", True),
        ("config_safety", "task_correctness", True),
        ("layout_safety", "task_correctness", True),
    ]
    checks: dict[str, dict] = {}
    for check_id, axis, blocking in check_specs:
        metrics = compute_check_metrics(all_cases, check_id, axis, blocking)
        # Only enable blocking when calibration separation is clean.
        metrics["blocking"] = bool(blocking and metrics["controls_clean"] and metrics["known_bad_detected"])
        metrics["calibrated_blocking_ok"] = metrics["blocking"]
        if axis == "producer_confidence" and not metrics["blocking"]:
            metrics["advisory_reason"] = "calibration did not establish zero false fires plus known-bad detection"
        checks[check_id] = metrics
    deterministic = perf.get("deterministic_counters", {})
    deterministic_blocking = not bool(deterministic.get("fired", True))
    perf["deterministic_counters"]["blocking"] = deterministic_blocking
    perf["deterministic_counters"]["calibrated_blocking_ok"] = deterministic_blocking
    return {
        "schema_version": SCHEMA_VERSION,
        "checker_sha256": checker_fingerprint(),
        "rules": {
            "file_length_threshold": THRESHOLDS["file_length"],
            "function_length_threshold": THRESHOLDS["function_length"],
            "complexity_threshold": THRESHOLDS["complexity"],
            "duplication_window": THRESHOLDS["duplication_window"],
            "duplication_max_windows": THRESHOLDS["duplication_max_windows"],
            "dynamic_access_allowlist": sorted(check_boundaries.ALLOWLIST_DYNAMIC.keys()),
            "duplication_exclusions": DUPLICATION_EXCLUSIONS,
            "baseline_profile_runs": THRESHOLDS["baseline_profile_runs"],
            "regression_profile_runs": THRESHOLDS["regression_profile_runs"],
        },
        "checks": checks,
        "control_cases": controls,
        "known_bad_cases": known_bad,
        "performance": perf,
        "gameplay_calibration": gameplay,
        "corpus": {
            "controls": len(controls),
            "known_bad": len(known_bad),
            "controls_all_clean": all(not c["fired"] for c in controls),
            "known_bad_all_detected": all(c["fired"] for c in known_bad),
        },
    }


def verify_calibration_report(report: dict) -> list[str]:
    problems: list[str] = []
    if not isinstance(report, dict):
        return ["calibration report is not a JSON object"]
    if report.get("schema_version") != SCHEMA_VERSION:
        problems.append(f"calibration schema_version mismatch: {report.get('schema_version')!r}")
    required = ["checker_sha256", "rules", "checks", "control_cases", "known_bad_cases", "performance", "gameplay_calibration"]
    for key in required:
        if key not in report:
            problems.append(f"calibration missing key: {key}")
    if report.get("checker_sha256") != checker_fingerprint():
        problems.append("calibration report is stale (rules/fixtures/checker changed); run make quality-calibrate")
    controls = report.get("control_cases", [])
    known_bad = report.get("known_bad_cases", [])
    if not isinstance(controls, list) or not controls:
        problems.append("calibration control_cases missing or empty")
    else:
        for case in controls:
            if bool(case.get("fired", True)) or bool(case.get("expected_fire", False)):
                problems.append(f"control case fired: {case.get('name')}")
    if not isinstance(known_bad, list) or not known_bad:
        problems.append("calibration known_bad_cases missing or empty")
    else:
        for case in known_bad:
            if not bool(case.get("fired", False)) or not bool(case.get("expected_fire", True)):
                problems.append(f"known-bad case did not fire: {case.get('name')}")
    checks = report.get("checks", {})
    if not isinstance(checks, dict) or not checks:
        problems.append("calibration checks missing")
    else:
        for check_id, metrics in checks.items():
            for field in ["axis", "blocking", "tp", "fp", "tn", "fn", "precision", "recall", "false_positive_rate"]:
                if field not in metrics:
                    problems.append(f"check {check_id} missing metric {field}")
            if float(metrics.get("precision", 0.0)) < 0.0 or float(metrics.get("recall", 0.0)) > 1.0:
                problems.append(f"check {check_id} metrics out of range")
            if not bool(metrics.get("controls_clean", False)):
                problems.append(f"check {check_id} has false fires on controls")
            if not bool(metrics.get("known_bad_detected", False)):
                problems.append(f"check {check_id} failed known-bad detection")
    perf = report.get("performance", {})
    if not isinstance(perf, dict):
        problems.append("performance section invalid")
    else:
        if perf.get("regression_detection_rate", 0.0) < 0.8:
            problems.append("wall-clock regression fixture detection rate below target")
        if perf.get("control_false_positive_rate", 1.0) > 0.2:
            problems.append("wall-clock control false-positive rate above target")
        det = perf.get("deterministic_counters", {})
        if not isinstance(det, dict) or det.get("fired", True):
            problems.append("deterministic performance counters control failed")
    gameplay = report.get("gameplay_calibration", {})
    if not isinstance(gameplay, dict) or not gameplay.get("ok", False):
        problems.append("gameplay calibration report is missing or control group not ok")
    return problems


def print_report(summary: dict, prod: dict) -> None:
    print("== Quality report ==")
    print(f"sources={prod['source_count']} functions={prod['function_count']}")
    for check_id, data in prod["findings"].items():
        state = "FIRE" if data.get("fired") else "ok"
        extra = ""
        if check_id == "dynamic_access":
            extra = f" total={data.get('total_calls', 0)} allowlisted={data.get('allowlisted_calls', 0)}"
        elif check_id in ("file_length", "function_length", "complexity", "duplication"):
            extra = f" details={len(data.get('details', []))}"
        print(f"  {state:4s} {check_id}{extra}")
    if "deterministic_counters" in summary:
        det = summary["deterministic_counters"]
        print(f"  {'FIRE' if det.get('fired') else 'ok':4s} deterministic_performance_counters error={det.get('error', '')!r}")
    print("allowlisted dynamic boundaries: " + ", ".join(sorted(check_boundaries.ALLOWLIST_DYNAMIC.keys())))


def mode_report() -> int:
    prod = analyze_production_tree()
    det = run_deterministic_counters()
    print_report({"deterministic_counters": det}, prod)
    return 0


def mode_calibrate() -> int:
    prod = analyze_production_tree()
    report = build_calibration_report(prod)
    CALIBRATION_PATH.parent.mkdir(parents=True, exist_ok=True)
    CALIBRATION_PATH.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    problems = verify_calibration_report(report)
    print("calibration report:", CALIBRATION_PATH.relative_to(ROOT).as_posix())
    for check_id, metrics in sorted(report["checks"].items()):
        print(
            f"  {check_id}: tp={metrics['tp']} fp={metrics['fp']} tn={metrics['tn']} fn={metrics['fn']} "
            f"precision={metrics['precision']:.2f} recall={metrics['recall']:.2f} blocking={metrics['blocking']}"
        )
    perf = report["performance"]
    print(
        f"  performance: baseline_median={perf['baseline_median_us_per_tick']:.1f}us "
        f"p95={perf['baseline_p95_us_per_tick']:.1f}us threshold={perf['threshold_us_per_tick']:.1f}us "
        f"fixture_detection={perf['regression_detection_rate']:.2f} blocking={perf['blocking']}"
    )
    if problems:
        for problem in problems:
            print("CALIBRATION FAIL:", problem, file=sys.stderr)
        return 1
    print("calibration: OK")
    return 0


def mode_verify() -> int:
    if not CALIBRATION_PATH.exists():
        print("quality calibration: missing calibration report", file=sys.stderr)
        return 1
    try:
        report = json.loads(CALIBRATION_PATH.read_text(encoding="utf-8"))
    except Exception as exc:  # noqa: BLE001
        print(f"quality calibration: invalid JSON: {exc}", file=sys.stderr)
        return 1
    problems = verify_calibration_report(report)
    if problems:
        for problem in problems:
            print("QUALITY CALIBRATION FAIL:", problem, file=sys.stderr)
        return 1
    print("quality calibration: OK")
    return 0


def mode_lint() -> int:
    prod = analyze_production_tree()
    # Exact outcome: startup/boot errors always block.
    if prod["findings"]["boot_log"]["fired"]:
        print("LINT FAIL: startup boot log contains script/parse/load errors", file=sys.stderr)
        for line in prod["findings"]["boot_log"]["details"]:
            print("  " + str(line), file=sys.stderr)
        return 1
    report: dict | None = None
    calibration_note = "report-only (no calibration report yet)"
    if CALIBRATION_PATH.exists():
        try:
            report = json.loads(CALIBRATION_PATH.read_text(encoding="utf-8"))
        except Exception as exc:  # noqa: BLE001
            print(f"LINT FAIL: calibration report invalid JSON: {exc}", file=sys.stderr)
            return 1
        problems = verify_calibration_report(report)
        stale = [p for p in problems if "stale" in p]
        if stale:
            for problem in problems:
                print("LINT FAIL:", problem, file=sys.stderr)
            return 1
        calibration_note = "calibrated"
    else:
        print("quality lint: advisory (no calibration report; run make quality-calibrate)")

    # Exact architecture/config/layout gates always block.
    exact_checks = [
        "architecture_autoloads",
        "architecture_untyped_board",
        "architecture_missing_references",
        "architecture_uid_sidecars",
        "config_safety",
        "layout_safety",
    ]
    if os.environ.get("CI"):
        exact_checks.append("architecture_untracked_gd")
    failures: list[str] = []
    for check_id in exact_checks:
        data = prod["findings"][check_id]
        if data.get("fired"):
            failures.append(f"{check_id}: {data.get('details')}")
    if prod["findings"]["architecture_untracked_gd"].get("details") and not os.environ.get("CI"):
        print("quality lint: note: working tree has untracked project sources (enforced in CI)")

    calibrated_checks: dict[str, dict] = {}
    if report is not None:
        calibrated_checks = report.get("checks", {})
    # Deterministic operation counters are exact and always blocking once present.
    det = run_deterministic_counters()
    if det.get("fired"):
        failures.append(f"deterministic_performance_counters: {det.get('error') or det.get('scenarios')}")

    # Producer-confidence gates block only when the calibration report says so.
    if report is not None:
        for check_id, metrics in calibrated_checks.items():
            if not bool(metrics.get("blocking", False)):
                continue
            if check_id == "boot_log":
                continue
            data = prod["findings"].get(check_id)
            if data is not None and data.get("fired"):
                failures.append(f"{check_id}: {data.get('details')}")
    else:
        # Pre-calibration mode: report producer-confidence findings without blocking.
        for check_id in ["dynamic_access", "file_length", "function_length", "complexity", "duplication"]:
            if prod["findings"][check_id].get("fired"):
                print(f"quality lint: advisory {check_id}: {prod['findings'][check_id].get('details')}")

    if failures:
        print("LINT FAIL:", file=sys.stderr)
        for failure in failures:
            print("  " + failure, file=sys.stderr)
        return 1
    print(f"quality lint: OK ({calibration_note}; deterministic counters clean)")
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", nargs="?", default="report", choices=["report", "calibrate", "lint", "verify"])
    args = parser.parse_args(argv)
    if args.mode == "report":
        return mode_report()
    if args.mode == "calibrate":
        return mode_calibrate()
    if args.mode == "lint":
        return mode_lint()
    return mode_verify()


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))

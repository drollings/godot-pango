#!/usr/bin/env python3
"""Fail a headless boot when Godot reports script or resource load errors.

Godot can exit 0 after failing to load a script, so the boot log is the source
of truth for startup correctness. Only startup/diagnostic patterns are scanned;
expected runtime warnings from verification suites are outside this tool's scope.
"""

from __future__ import annotations

import argparse
import sys
import tempfile
from pathlib import Path

FORBIDDEN = (
    "SCRIPT ERROR",
    "Parse Error",
    "Failed to load script",
    "ERROR: Failed to load",
)

ALLOWED_INLINE = (
    # A scene may intentionally report this for an optional asset; none are
    # currently expected during boot. Keep the escape hatch explicit.
    "OPTIONAL ASSET UNAVAILABLE",
)


def find_errors(text: str) -> list[str]:
    hits: list[str] = []
    for line in text.splitlines():
        if any(marker in line for marker in ALLOWED_INLINE):
            continue
        if any(marker in line for marker in FORBIDDEN):
            hits.append(line)
    return hits


def _self_test() -> int:
    clean = "Godot Engine v4.7.2.stable\nPango booted.\n"
    dirty = "Godot Engine v4.7.2.stable\nSCRIPT ERROR: Parse Error: missing class\n"
    future = "ERROR: Failed to load res://scripts/future.gd\n"
    optional = "SCRIPT ERROR: OPTIONAL ASSET UNAVAILABLE\n"
    failures = 0
    if find_errors(clean):
        print("self-test FAIL: clean boot log fired")
        failures += 1
    if not find_errors(dirty):
        print("self-test FAIL: script error did not fire")
        failures += 1
    if not find_errors(future):
        print("self-test FAIL: failed-to-load did not fire")
        failures += 1
    if find_errors(optional):
        print("self-test FAIL: explicit optional marker fired")
        failures += 1
    with tempfile.TemporaryDirectory() as tmp:
        fixture = Path(tmp) / "boot.log"
        fixture.write_text(dirty, encoding="utf-8")
        if not find_errors(fixture.read_text(encoding="utf-8")):
            print("self-test FAIL: fixture file did not fire")
            failures += 1
    if failures:
        return 1
    print("boot log checker self-test: OK")
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", nargs="?", help="Godot boot log to scan")
    parser.add_argument("--self-test", action="store_true", help="run control cases")
    args = parser.parse_args(argv)
    if args.self_test:
        return _self_test()
    if not args.log:
        parser.error("log path is required unless --self-test is used")
    path = Path(args.log)
    if not path.exists():
        print(f"boot log checker: missing log {path}", file=sys.stderr)
        return 2
    hits = find_errors(path.read_text(encoding="utf-8", errors="replace"))
    if hits:
        print("boot log checker: Godot reported startup errors:", file=sys.stderr)
        for line in hits:
            print(f"  {line}", file=sys.stderr)
        return 1
    print("boot log checker: clean")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))

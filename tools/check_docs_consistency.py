#!/usr/bin/env python3
"""Documentation consistency checks for AGENTS.md / README.md.

Fails when docs mention retired identifiers, stale counts/floors, unknown
make targets, or script paths that do not exist on disk.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

RETIRED = ["GameSystemBase", "GameConfig"]
STALE_STRINGS = ["all 5 headless", "all 5 deterministic", "all 5 verification suites"]


def _make_targets() -> set[str]:
    text = (ROOT / "Makefile").read_text(encoding="utf-8")
    return set(re.findall(r"^([A-Za-z0-9_-]+):", text, re.M))


def check() -> list[str]:
    problems: list[str] = []
    docs = {}
    for name in ("AGENTS.md", "README.md"):
        path = ROOT / name
        docs[name] = path.read_text(encoding="utf-8") if path.exists() else ""
        if not path.exists():
            problems.append(f"{name} missing")
    for name, text in docs.items():
        for token in RETIRED:
            for m in re.finditer(rf"\b{token}\b", text):
                if token == "GameConfig" and text[m.start():m.start() + 30].startswith("GameConfigPersistence"):
                    continue
                line = text[:m.start()].count("\n") + 1
                problems.append(f"{name}:{line}: retired identifier {token}")
        for stale in STALE_STRINGS:
            if stale in text:
                problems.append(f"{name}: stale string {stale!r}")
        if re.search(r"floored at 0\.05|floor[^\n]*0\.05", text):
            problems.append(f"{name}: stale blocked-peck floor 0.05")
        for m in re.finditer(r"\bmake\s+([a-z][a-z0-9_-]+)", text):
            target = m.group(1)
            if target in ("sure", "a", "an", "the"):
                continue
            if target not in _make_targets():
                line = text[:m.start()].count("\n") + 1
                problems.append(f"{name}:{line}: unknown make target {target}")
        for m in re.finditer(r"`((?:scripts|tools)/[A-Za-z0-9_./-]+\.(?:gd|py|gd\.txt))`", text):
            rel = m.group(1)
            if not (ROOT / rel).exists():
                line = text[:m.start()].count("\n") + 1
                problems.append(f"{name}:{line}: referenced path missing {rel}")
    return problems


def main() -> int:
    problems = check()
    for problem in problems:
        print(f"docs: {problem}", file=sys.stderr)
    if problems:
        return 1
    print("docs consistency: OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

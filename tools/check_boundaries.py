#!/usr/bin/env python3
"""Report-only architecture boundary scan for production scripts.

Checks for bare autoload global identifiers and lists dynamic get/set/call
usage. The allowlist records reviewed service/JSON/Callable boundaries; the
check exits non-zero only for bare autoload identifiers (an exact rule).
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPTS = ROOT / "scripts"

AUTOLOADS = ("GameManager", "SoundManager", "SvgManager", "EffectManager", "GraphicsSettings", "DLog")

ALLOWLIST_DYNAMIC = {
    "game_services.gd": "typed service anti-corruption boundary",
    "game_config.gd": "compatibility service façade",
    "game_config_persistence.gd": "JSON payload boundary",
    "game_manager.gd": "JSON config/keybinding boundary",
    "game_drawing.gd": "Callable SVG provider invocation",
    "utils.gd": "Callable predicate invocation",
    "main.gd": "overlay signal/property bridge",
    "sound_manager.gd": "audio config dictionary/reflection-free lookup",
    "grid_board.gd": "event dictionary payload lookup",
    "level_complete.gd": "summary dictionary lookup",
    "ui.gd": "summary/combo dictionary lookup",
    "title_screen.gd": "Callable menu action invocation",
    "pause_menu.gd": "Callable menu callback invocation",
    "ui_kit.gd": "Callable button callback invocation",
}


def strip_comments_and_strings(text: str) -> str:
    out = []
    for line in text.splitlines():
        # Remove comments outside simple string tracking.
        in_str = None
        escape = False
        cleaned = []
        i = 0
        while i < len(line):
            ch = line[i]
            if in_str:
                if escape:
                    escape = False
                elif ch == "\\":
                    escape = True
                elif ch == in_str:
                    in_str = None
                cleaned.append(" ")
            else:
                if ch == "#":
                    break
                if ch in ('"', "'"):
                    in_str = ch
                    cleaned.append(" ")
                else:
                    cleaned.append(ch)
            i += 1
        out.append("".join(cleaned))
    return "\n".join(out)


def scan_text(rel: str, text: str) -> tuple[list[tuple[str, int, str]], list[tuple[str, int, str]]]:
    """Return (dynamic_hits, bare_autoload_hits) for one source text."""
    dynamic_hits: list[tuple[str, int, str]] = []
    bare_hits: list[tuple[str, int, str]] = []
    cleaned = strip_comments_and_strings(text)
    for lineno, line in enumerate(cleaned.splitlines(), 1):
        for word in AUTOLOADS:
            if re.search(rf"\b{word}\b", line):
                bare_hits.append((rel, lineno, line.strip()))
        for match in re.finditer(r"\.(get|set|call|callv)\(", line):
            dynamic_hits.append((rel, lineno, match.group(1)))
    return dynamic_hits, bare_hits


def main() -> int:
    dynamic_hits: list[tuple[str, int, str]] = []
    bare_hits: list[tuple[str, int, str]] = []
    for path in sorted(SCRIPTS.rglob("*.gd")):
        rel = path.relative_to(SCRIPTS).as_posix()
        text = path.read_text(encoding="utf-8")
        file_dynamic, file_bare = scan_text(rel, text)
        dynamic_hits.extend(file_dynamic)
        bare_hits.extend(file_bare)
    print("== Boundary report (report-only except bare autoload identifiers) ==")
    unallowed: dict[str, list[tuple[int, str]]] = {}
    for rel, lineno, kind in dynamic_hits:
        if rel in ALLOWLIST_DYNAMIC:
            continue
        unallowed.setdefault(rel, []).append((lineno, kind))
    allowed_count = len(dynamic_hits) - sum(len(v) for v in unallowed.values())
    print(f"dynamic access calls: {len(dynamic_hits)} total, {allowed_count} in allowlisted boundaries")
    for rel, hits in sorted(unallowed.items()):
        for lineno, kind in hits:
            print(f"  unallowlisted dynamic .{kind}(): scripts/{rel}:{lineno}")
    print("allowlisted boundaries:")
    for rel, reason in sorted(ALLOWLIST_DYNAMIC.items()):
        print(f"  scripts/{rel}: {reason}")
    if bare_hits:
        print("bare autoload identifiers found:", file=sys.stderr)
        for rel, lineno, line in bare_hits:
            print(f"  scripts/{rel}:{lineno}: {line}", file=sys.stderr)
        return 1
    print("bare autoload identifiers: none")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

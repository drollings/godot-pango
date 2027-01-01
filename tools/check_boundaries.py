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



REMOVED_LEGACY_SYMBOLS = (
    "GameServices",
    "LegacyGameServicesPorts",
    "configure_services",
    "configure_overlay_ports",
    "legacy_services",
    "shove_block_at",
    "stream_paths_for_files",
    "resolve_spec_stream_paths",
    "SFX_FILES",
    "EVENT_STEMS",
    "SoundEvent",
    "to_legacy_dict",
    "USE_NATIVE_ELLIPSE",
    "NATIVE_ELLIPSE_AA_FILL",
    "NATIVE_ELLIPSE_AA_OUTLINE",
    "push_lunge_val",
    "_fallback_players",
    "_try_load_board_for_round",
)


def legacy_symbol_hits(rel: str, text: str) -> list[tuple[str, int, str, str]]:
    """Exact production-script scan for removed legacy symbols (code only)."""
    if not rel.startswith("scripts/"):
        return []
    clean = strip_comments_and_strings(text)
    hits: list[tuple[str, int, str, str]] = []
    for lineno, line in enumerate(clean.splitlines(), 1):
        for symbol in REMOVED_LEGACY_SYMBOLS:
            if re.search(rf"\b{re.escape(symbol)}\b", line):
                hits.append((rel, lineno, line.strip(), symbol))
    return hits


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
    import json as _json
    rules: dict = {}
    policy_path = ROOT / "tools" / "golden" / "quality_policy.json"
    if policy_path.exists():
        try:
            rules = (_json.loads(policy_path.read_text(encoding="utf-8")) or {}).get("rules", {}) or {}
        except Exception:  # noqa: BLE001
            rules = {}
    dynamic_hits: list[tuple[str, int, str]] = []
    bare_hits: list[tuple[str, int, str]] = []
    fired: list[tuple[str, int, str, str]] = []
    legacy_hits: list[tuple[str, int, str, str]] = []
    for path in sorted(SCRIPTS.rglob("*.gd")):
        rel = path.relative_to(SCRIPTS).as_posix()
        text = path.read_text(encoding="utf-8")
        file_dynamic, file_bare = scan_text(rel, text)
        dynamic_hits.extend(file_dynamic)
        bare_hits.extend(file_bare)
        fired.extend(dynamic_hits_v2(rel, text, rules))
        legacy_hits.extend(legacy_symbol_hits("scripts/" + rel, text))
    print("== Boundary report (v2 typed dynamic-access policy; exact legacy/bare rules block) ==")
    print(f"dynamic access calls: {len(dynamic_hits)} raw, {len(fired)} fired under v2 typed policy")
    for rel, lineno, kind, receiver in fired:
        print(f"  fired .{kind}({receiver}): scripts/{rel}:{lineno}")
    if bare_hits:
        print("bare autoload identifiers found:", file=sys.stderr)
        for rel, lineno, line in bare_hits:
            print(f"  scripts/{rel}:{lineno}: {line}", file=sys.stderr)
    else:
        print("bare autoload identifiers: none")
    if legacy_hits:
        print("removed legacy symbols found:", file=sys.stderr)
        for rel, lineno, line, symbol in legacy_hits:
            print(f"  {rel}:{lineno}: {symbol}: {line}", file=sys.stderr)
    else:
        print("removed legacy symbols: none")
    return 1 if bare_hits or legacy_hits else 0




# ---------------------------------------------------------------------------
# v2 typed dynamic-access policy.
#
# Receivers are recognized as Callable / Dictionary only from explicit type
# annotations in the same file (var/const declarations and parameters).
# Symbol-scoped allowlists (rules["dynamic_allowlist_symbols"]) exempt whole
# function spans; there are no whole-file exemptions.
# ---------------------------------------------------------------------------

ALLOWLIST_DYNAMIC_SYMBOLS: dict = {}


def _func_spans(text: str) -> list[tuple[str, int, int]]:
    lines = text.splitlines()
    out: list[tuple[str, int, int]] = []
    i = 0
    while i < len(lines):
        m = re.match(r"^(\s*)(?:static\s+)?func\s+([A-Za-z_]\w*)", lines[i])
        if not m:
            i += 1
            continue
        indent = len(m.group(1).expandtabs(4))
        name = m.group(2)
        j = i + 1
        # Multiline signature: consume continuation lines until the header
        # line ends with ':' (outside strings/comments already stripped).
        header = lines[i]
        while j < len(lines) and not header.rstrip().endswith(":"):
            header = lines[j]
            j += 1
        while j < len(lines):
            raw = lines[j]
            if not raw.strip() or raw.lstrip().startswith("#"):
                j += 1
                continue
            lead = raw[: len(raw) - len(raw.lstrip())]
            if len(lead.expandtabs(4)) <= indent and not raw.lstrip().startswith((")", "]", "}")):
                break
            j += 1
        end = j
        while end > i + 1 and (not lines[end - 1].strip() or lines[end - 1].lstrip().startswith("#")):
            end -= 1
        out.append((name, i + 1, end))
        i = j
    return out


def typed_receiver_kinds(text: str) -> dict[str, set[str]]:
    """Map identifier -> {'Callable'} / {'Dictionary'} from annotations."""
    cleaned = strip_comments_and_strings(text)
    kinds: dict[str, set[str]] = {}
    for m in re.finditer(r"\b([A-Za-z_]\w*)\s*:\s*(Callable|Dictionary)\b", cleaned):
        kinds.setdefault(m.group(1), set()).add(m.group(2))
    for m in re.finditer(r"\bconst\s+([A-Za-z_]\w*)(?:\s*:\s*Dictionary)?\s*:?=\s*\{", cleaned):
        kinds.setdefault(m.group(1), set()).add("Dictionary")
    for m in re.finditer(r"\bvar\s+([A-Za-z_]\w*)\s*:=\s*\{", cleaned):
        kinds.setdefault(m.group(1), set()).add("Dictionary")
    return kinds


def dynamic_hits_v2(rel: str, text: str, rules: dict | None = None) -> list[tuple[str, int, str, str]]:
    """Fired dynamic-access hits: (rel, lineno, kind, receiver_chain)."""
    rules = rules or {}
    allow = rules.get("dynamic_allowlist_symbols", {}) or {}
    allowed_funcs = set(allow.get(rel, []))
    spans = _func_spans(text) if allowed_funcs else []
    kinds = typed_receiver_kinds(text)
    hits: list[tuple[str, int, str, str]] = []
    cleaned = strip_comments_and_strings(text)
    for lineno, line in enumerate(cleaned.splitlines(), 1):
        if allowed_funcs and any(name in allowed_funcs and start <= lineno <= end for name, start, end in spans):
            continue
        for m in re.finditer(r"([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)\.(callv|call|get|set)\(", line):
            chain = m.group(1)
            kind = m.group(2)
            base = chain.split(".")[0]
            single = "." not in chain
            if kind in ("callv", "set"):
                hits.append((rel, lineno, kind, chain))
            elif kind == "call":
                if not (single and "Callable" in kinds.get(base, set())):
                    hits.append((rel, lineno, kind, chain))
            elif kind == "get":
                if not (single and "Dictionary" in kinds.get(base, set())):
                    hits.append((rel, lineno, kind, chain))
    return hits


if __name__ == "__main__":
    raise SystemExit(main())

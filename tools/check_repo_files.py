#!/usr/bin/env python3
"""Verify repository policy for Godot sources and local UID sidecars.

Policy (exact):
1. Every ``.gd`` under ``scripts/`` and ``tools/`` has its ``.gd.uid``
   sidecar present on disk (after ``make init``).
2. Those ``.uid`` files are ignored by ``.gitignore`` and never tracked.
3. ``git ls-files`` contains zero ``.uid`` paths.
4. ``.gd`` sources are tracked (advisory locally, strict under ``--strict``
   or CI).

Local sidecars are generated files; they must exist for a healthy import
cache but must not be committed.
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE_DIRS = ("scripts", "tools")


def _git(root: Path, *args: str, input_text: str | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", *args], cwd=root, text=True, input=input_text,
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False,
    )


def _project_sources(root: Path) -> list[str]:
    out: list[str] = []
    for directory in SOURCE_DIRS:
        base = root / directory
        if not base.exists():
            continue
        for path in sorted(base.rglob("*.gd")):
            out.append(path.relative_to(root).as_posix())
    return out


def _problems(root: Path, strict: bool) -> list[str]:
    problems: list[str] = []
    if _git(root, "rev-parse", "--is-inside-work-tree").returncode != 0:
        return ["not a git work tree"]
    tracked_result = _git(root, "ls-files", "-z")
    if tracked_result.returncode != 0:
        return [f"git ls-files failed: {tracked_result.stderr.strip()}"]
    tracked = {p for p in tracked_result.stdout.split("\0") if p}

    tracked_uids = sorted(p for p in tracked if p.endswith(".uid"))
    for rel in tracked_uids:
        problems.append(f"tracked .uid sidecar violates ignore policy: {rel}")

    sources = _project_sources(root)
    missing_uid: list[str] = []
    uid_paths: list[str] = []
    for rel in sources:
        uid_paths.append(rel + ".uid")
        if not (root / (rel + ".uid")).exists():
            missing_uid.append(rel + ".uid")
    for rel in missing_uid:
        problems.append(f"missing local UID sidecar: {rel}")

    # Batch ignore check: paths printed by check-ignore are the ignored ones.
    if uid_paths:
        proc = _git(root, "check-ignore", "--stdin", input_text="\n".join(uid_paths) + "\n")
        ignored = {p for p in proc.stdout.splitlines() if p}
        for rel in uid_paths:
            if rel not in ignored:
                problems.append(f"UID sidecar is not git-ignored: {rel}")

    if strict:
        for rel in sources:
            if rel not in tracked:
                problems.append(f"source is not tracked: {rel}")
    return problems


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--strict", action="store_true", help="fail on untracked sources")
    parser.add_argument("--self-test", action="store_true", help="run control cases in temp repos")
    parser.add_argument("--root", default=str(ROOT))
    args = parser.parse_args(argv)

    root = Path(args.root)
    if args.self_test:
        return _self_test()
    strict = args.strict or bool(os.environ.get("CI"))
    problems = _problems(root, strict)
    if problems:
        for p in problems:
            print(f"repository check: {p}", file=sys.stderr)
        print("repository check: FAIL", file=sys.stderr)
        return 1
    print("repository check: project .gd sources tracked and local .uid sidecars present and ignored")
    return 0


def _init_repo(path: Path) -> None:
    path.mkdir(parents=True, exist_ok=True)
    _git(path, "init", "-q")
    _git(path, "config", "user.email", "test@localhost")
    _git(path, "config", "user.name", "Repo Check Test")


def _make_case(base: Path, *, uid_on_disk: bool, uid_tracked: bool, ignore_rule: bool) -> Path:
    repo = base / "repo"
    _init_repo(repo)
    (repo / "scripts").mkdir()
    (repo / "a.gd").write_text("extends Node\n", encoding="utf-8")
    (repo / "scripts" / "b.gd").write_text("extends RefCounted\n", encoding="utf-8")
    if ignore_rule:
        (repo / ".gitignore").write_text("*.uid\n", encoding="utf-8")
    if uid_on_disk:
        (repo / "scripts" / "b.gd.uid").write_text("uid://abc\n", encoding="utf-8")
    _git(repo, "add", "-A")
    if uid_tracked:
        _git(repo, "add", "-f", "scripts/b.gd.uid")
    return repo


def _self_test() -> int:
    failures = 0

    def expect(label: str, cond: bool) -> None:
        nonlocal failures
        print(f"self-test {'OK  ' if cond else 'FAIL'} {label}")
        if not cond:
            failures += 1

    cases = [
        ("ignored local uid present passes", dict(uid_on_disk=True, uid_tracked=False, ignore_rule=True), True),
        ("missing local uid fails", dict(uid_on_disk=False, uid_tracked=False, ignore_rule=True), False),
        ("force-tracked uid fails", dict(uid_on_disk=True, uid_tracked=True, ignore_rule=True), False),
        ("missing ignore rule fails", dict(uid_on_disk=True, uid_tracked=False, ignore_rule=False), False),
    ]
    for label, kwargs, should_pass in cases:
        with tempfile.TemporaryDirectory(prefix="pango-repo-check-") as td:
            repo = _make_case(Path(td), **kwargs)
            problems = _problems(repo, strict=True)
            expect(label, (not problems) == should_pass)

    if failures:
        print(f"repository check self-test: FAIL ({failures})")
        return 1
    print("repository check self-test: OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

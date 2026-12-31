#!/usr/bin/env python3
"""Materialize a clean-tree snapshot of the working tree without touching
the developer repository's index, HEAD, or refs.

Tracked files are copied from ``git ls-files``; untracked files are included
only under source/resource directories and an explicit root allowlist, so
arbitrary root junk and generated caches stay out. ``*.uid`` sidecars are
local generated files (ignored by policy) and are never copied as tracked
content. The extracted directory receives its own throwaway git repository
so repository-file checks can run inside it.
"""

from __future__ import annotations

import argparse
import hashlib
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
UNTRACKED_INCLUDE_DIRS = ("scripts/", "tools/", "scenes/", "data/", ".github/")
UNTRACKED_INCLUDE_ROOT = {".gdlint", "requirements-dev.txt"}
EXCLUDE_SUFFIXES = (".uid",)
EXCLUDE_PARTS = {".godot", "build", "__pycache__"}


def _git(root: Path, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", *args], cwd=root, text=True,
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False,
    )


def _excluded(rel: str) -> bool:
    if rel.endswith(EXCLUDE_SUFFIXES):
        return True
    parts = set(Path(rel).parts)
    return bool(parts & EXCLUDE_PARTS)


def collect_files(root: Path) -> list[str]:
    tracked = _git(root, "ls-files", "-z", "--cached")
    tracked_set = {p for p in tracked.stdout.split("\0") if p}
    untracked = _git(root, "ls-files", "-z", "--others", "--exclude-standard")
    untracked_set = {p for p in untracked.stdout.split("\0") if p}
    files: set[str] = set()
    for rel in tracked_set:
        if not _excluded(rel) and (root / rel).is_file():
            files.add(rel)
    for rel in untracked_set:
        if _excluded(rel):
            continue
        if rel.startswith(UNTRACKED_INCLUDE_DIRS) or "/" not in rel and rel in UNTRACKED_INCLUDE_ROOT:
            if (root / rel).is_file():
                files.add(rel)
    return sorted(files)


def tree_hash(root: Path, files: list[str]) -> str:
    digest = hashlib.sha256()
    for rel in files:
        digest.update(rel.encode("utf-8"))
        digest.update(b"\0")
        digest.update(hashlib.sha256((root / rel).read_bytes()).digest())
    return digest.hexdigest()


def extract(root: Path, dest: Path) -> int:
    if dest.exists() and any(dest.iterdir()):
        print(f"snapshot: destination is not empty: {dest}", file=sys.stderr)
        return 2
    dest.mkdir(parents=True, exist_ok=True)
    for rel in collect_files(root):
        target = dest / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(root / rel, target)
    _git(dest, "init", "-q")
    _git(dest, "config", "user.email", "snapshot@localhost")
    _git(dest, "config", "user.name", "Clean Snapshot")
    _git(dest, "add", "-A")
    _git(dest, "commit", "-qm", "clean-tree snapshot")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", default=str(ROOT))
    parser.add_argument("--print-tree", action="store_true", help="print content tree hash and exit")
    parser.add_argument("--extract", default=None, help="extract snapshot into directory")
    args = parser.parse_args(argv)
    root = Path(args.root)
    if args.extract:
        return extract(root, Path(args.extract))
    files = collect_files(root)
    if args.print_tree:
        print(tree_hash(root, files))
        return 0
    for rel in files:
        print(rel)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

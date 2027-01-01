## 1. The full top-leve maintenance cycle of this codebase.

# Regenerate any missing local sidecars if needed.
make init

make repo-check
make lint
```

Notes:
- `git rm --cached` preserves the local `.uid` files, which Godot needs locally.
- Once untracked and ignored, `git check-ignore` recognizes them and `repo-check --strict` passes.
- `make clean-clone-check` already passes because its snapshot excludes `.uid` files and creates a fresh repository where they are untracked/ignored.
- If git writes remain permanently forbidden, local `make lint` cannot become green without weakening the repository policy, which is not recommended.

## 2. Missing `gdformat` / `gdlint`

The project pins the formatter/linter in `requirements-dev.txt` as `gdtoolkit==4.8.0`. Install it where `make` can find the commands on `PATH`, for example:

```bash
python3 -m venv ~/.venvs/pango-dev
source ~/.venvs/pango-dev/bin/activate
python3 -m pip install -r requirements-dev.txt

# Verify tools are visible.
which gdformat gdlint

make format-check
make gd-lint
```

If `format-check` reports differences in files changed during this work, apply formatting and re-run the gates:

```bash
make format
make format-check
make gd-lint
make smoke
make test
make clean-clone-check
```

Important: because `gdformat` was unavailable during implementation, the formatting gate has not actually been exercised against the edited GDScript files. It should be run after installing `gdtoolkit`, and any formatter-only changes reviewed before finalizing.

## Recommended final validation sequence

Once both caveats are addressed:

```bash
make clean-clone-check
make format-check
make gd-lint
make lint
make perf-verify
make test
```

All of these except the two blocked tools already passed; `make clean-clone-check` passed completely, including lint, strict repo checks, self-tests, and all 10 suites.

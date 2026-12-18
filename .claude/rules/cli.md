---
description: The px command line (cli/), its packaging and installers.
paths:
  - "cli/**"
  - "pyproject.toml"
  - "install.sh"
  - "install.ps1"
---

## Packaging
- Python, stdlib only, one module `px_cli/__init__.py`; hatchling copies `template/`, `docs/` and `CHANGELOG.md` into the package (`px_cli_wheel`, `tests/wheel.cmake`), an editable install uses the checkout's.
- Installed with `uv tool install "git+<repo>@v<x>"`, via `install.sh` / `install.ps1` (uv first if missing; keep them in step; the release job pins their `tag`).

## Commands
- `init [<name>] [--name <n>]` copies the shipped template (`myproj` renamed (`--name`, else the dir's), `git init` unless inside a repo, non-empty dir asked or `--force`; its own files kept, listed, but `cmake/px/` replaced unless newer).
- `upgrade` replaces the project's `cmake/px/` with the shipped one (never backwards; prints CHANGELOG sections).
- `migrate-check <old compile_commands.json>` pairs the root `compile_commands.json`'s sources with an old build's by longest path tail (2+ parts when a name has several files, else listed as name-only matches; old sources under their CMake build dir skipped; a dir all on one side is one line (`by_dir`); stale copies, dropped sources; exit 1 on differences; `px_cli_migrate_check`, `fixtures/migrate_check`).
- `docs [<topic>]` lists the shipped docs or prints `docs/<topic>.md` (outside projects too; `px_cli_docs*`).
- `set-remote <url>` adds or replaces the project repo's origin (refused inside an outer repo).
- `self update [<v>]` reinstalls from the git repo it came from (`direct_url.json`): GitHub's `releases/latest` (published only after green CI; never downgrades), elsewhere the highest tag.
- Other commands only trigger `cmake`/`ctest`/`utils/*.cmake` (`-k`; after `--`: build tool for `build`, ctest for `test`, program for `run`), run with the terminal (exit codes passed through).

## Behaviour
- Finds the project root by `cmake/px/px.cmake`, reads `.env`.
- Another compat release than its own (major, minor in 0.x) re-runs through `uvx` unless `PX_DIR` or `upgrade`.

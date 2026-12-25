---
description: The px command line (cli/), its packaging and installers.
paths:
  - "cli/**"
  - "pyproject.toml"
  - "install.sh"
  - "install.ps1"
---

## Packaging
- Python, stdlib only, one module `px_cli/__init__.py`; hatchling copies `template/`, `docs/`, `framework/`, `CHANGELOG.md` and `README.md` into the package (`px_cli_wheel`, `tests/wheel.cmake`), an editable install uses the checkout's.
- Installed with `uv tool install "git+<repo>@v<x>"`, via `install.sh` / `install.ps1` (uv first if missing; keep them in step; the release job pins their `tag`).

## Commands
- `init [<name>] [--name <n>]` copies the shipped template (`myproj` renamed (`--name`, else the dir's), `git init` on `main` (`symbolic-ref`, any git) unless inside a repo (`new_project_branch`), non-empty dir asked or `--force`; its own files kept, listed, but `cmake/px/` replaced unless newer; a kept `.gitignore` gets `PX_IGNORES` appended (`merge_gitignore`), a kept `CMakePresets.json` px's include (`merge_presets`, not with px's preset names), a kept CMakeLists.txt without `px_post_project(` ends on `px docs migrating`, not `px run` (`new_project_init_existing`, `tests/init_existing.cmake`)).
- `upgrade` replaces the project's `cmake/px/` with the shipped one (never backwards; prints CHANGELOG sections); the old one moves to `cmake/px_<old version>.bak/` (local edits kept; the template's `*.bak` ignores it; `template_compat` checks it).
- `migrate-check <old compile_commands.json>` pairs the root `compile_commands.json`'s sources with an old build's by longest path tail (2+ parts when a name has several files, else listed as name-only matches; old sources under their CMake build dir skipped; a dir all on one side is one line (`by_dir`); stale copies, dropped sources; exit 1 on differences; a path both compile pairs with itself (in-place moves; old and new listed per side); then the legacy targets in conversion order; `px_cli_migrate_check`, `fixtures/migrate_check`, `px_cli_legacy_migrate_check`).
- `list`: `<build>/px_targets.txt` of `active_preset`'s build dir (written by `__px_write_target_list` at the summary, top level only: `exe|lib|test <name> [<kind> <target>]`), else the CMakeLists.txt text scan (`Project.names`/`tests`) with a note (`new_project_list`, `px_cli_list_one_file_tests`); `legacy` rows (`Project.legacy`, split at most 3 times: a dir may hold spaces) as a numbered conversion order (`px_cli_legacy_list`).
- `docs [<topic>]` lists the shipped docs or prints `docs/<topic>.md`, `start` the shipped README (outside projects too; `px_cli_docs*`).
- `user <name>`: writes `cmake/presets/users/<name>.json` if missing (committed; includes `../../../CMakePresets.json`, a `<name>` configure preset inheriting `debug` plus build and test presets of its name (`new_project_user_cmake_build`, `_ctest`); px's preset names refused) and adds it to the include list of this machine's `CMakeUserPresets.json` (ignored by git; created, or extended keeping its JSON), never delegated (`new_project_user`, `_build`: `PX_DIR` from the file, unset in the environment).
- `--clang|--gcc|--msvc` (`Project.use_compiler`, after delegation): preset `<base>-<compiler>` with `CC`/`CXX` in `environment` (not `cacheVariables`: a compiler name re-passed at each configure), plus build and test presets, in `CMakeUserPresets.json` unless one of that name is listed; base: the chosen preset minus another compiler's suffix; versioned names when the plain one isn't on PATH (`px_cli_compiler_flags`, Linux with GCC and Clang).
- `run` without a name (`build_only_exe`): the only `exe` row of `px_targets.txt`, read again after the build (stale after a `px new`); none or several: an error naming them (`px_cli_run_only_exe`, `tests/run_only_exe.cmake`).
- `set-remote <url>` adds or replaces the project repo's origin (refused inside an outer repo).
- `self update [<v>]` reinstalls from the git repo it came from (`direct_url.json`): GitHub's `releases/latest` (published only after green CI; never downgrades), elsewhere the highest tag.
- `build`/`test` targets go through `Project.resolve` (`px list` names: a lib's `<target>` column, a one-file test without `test_`; others as given; `px_cli_build_lib_name`, `px_cli_test_one_file_name`); `test -j` reaches ctest; args argparse doesn't know say where they go (`px_cli_run_args_hint`); trees removed with `remove_tree` (read-only files, Windows); VS's compiler environment is the framework's (`configs/msvc_env.cmake`), not the CLI's.
- Other commands only trigger `cmake`/`ctest`/`utils/*.cmake` (`-k`; after `--`: build tool for `build`, ctest for `test`, program for `run`), run with the terminal (exit codes passed through).

## Behaviour
- Finds the project root by `cmake/px/px.cmake`. No `.env`: `Project.setting(<name>)` reads `PX_DIR`/`PX_DEPS_DIR` as the chosen preset's configure sees them, from `cmake --preset <p> -N` (CMake resolves includes, inherits, macros): `cacheVariables`, else `environment`, else `os.environ` (delegation, `seed`, `px_dir`).
- `seed`: installed from `v<its version>` of the repo the project fetches px from (`direct_url.json`), `px init` and `configure` copy its `framework/` into `<PX_DEPS_DIR (setting) or .deps>/px-v<version>` (project pinned to its version, no `PX_DIR` setting), so `px.cmake` fetches nothing (`new_project_seed_*`).
- Another compat release than its own (major, minor in 0.x) re-runs that release's px unless a `PX_DIR` setting, `upgrade`, `set-remote` or `user`: from `<PX_DEPS_DIR or .deps>/px-v<x>` when it is a full checkout (`checked_out`: `pyproject.toml` of that version + `cli/`; px.cmake's fetch is one, `seed`'s copy isn't), offline, by this Python with `<checkout>.cli/px_cli-<x>.dist-info` (px reads `VERSION` from its metadata) and the checkout's `cli/` first on `sys.path`; else `uvx --from git+<repo>@v<x>` (uv can't resolve a git tag offline) (`px_cli_delegate_offline`).

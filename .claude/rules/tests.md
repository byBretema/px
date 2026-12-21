---
description: px's test suite (fixtures, driver setups, what each test checks) and CI.
paths:
  - "tests/**"
  - "justfile"
  - ".github/**"
---

## Fixtures
- Template project fixtures (`tests/fixtures/<name>` with `projects/`: `libs_with_deps`, `nested_px_tsan_lock`, `template_example_project`, `header_visibility`; new tests use one when they can) are laid over template copies in `.build/tests/<name>/` (`tests/prepare.cmake`, the driver's `prepare` test, or `just prepare ALL|<name>...`; `.env` = `PX_DIR` etc., read by `px`); there `px` works (`px test test_race --tsan`; `uv tool install -e .` for the checkout's).
- Deliberate bugs are in-project tests expecting their report only with the matching check: `test_leak` (LSan), `test_hardened` (fortify / STL aborts, skip code 77), `test_uninit` (MSan), `test_race` (TSan).
- `template_example_project` uses its copy's own `.deps`: one deps dir can't hold the same dep with different patches (sources re-fetch back and forth). Its build also compiles each public header on its own (`verify_headers`).

## Driver setups
Driver setups (`docs/developing-px.md`) build in the copies' `.build/<setup>/`:
- `libs_release_lto_asan` (+ `_verify_headers`: never `hdr/detail/length.inl`, which `consume_*` use installed), `libs_multi_config` (installed into `.install/<setup>/`, `find_package`d by `consume_*` from `fixtures/find_package_consumer`), `libs_msan` (Clang), `libs_coverage` (`PX_ENABLE_COVERAGE` + `coverage` target; only where the compiler's tool is found).
- `nested_px_tsan_lock` (px parent, TSan, `cmake/deps.lock` pin of `lock_repo/`, `tests/lock.cmake`, `_compile_commands`: child sources in, deps out).
- `template_example_project` via the template's presets + format check, one-file tests (`tests/format_int.cpp`, `test_format_str.cpp`, `common/`; `_one_file_tests`), `_compile_commands` (root file: no dep sources), with `tidy=true` also `_tidy` (its EXCLUDE_FROM_ALL `tidy_finding` exe must get the template `.clang-tidy`'s finding).
- `px_cli_*` (the checkout editable in `.build/tests/px_cli` via uv: `list` everywhere).
- `new_project_*`: `px init newproj` + not-empty and `set-remote` (outer repo) refusals, `new_target.cmake`, configure fetching px from a local git repo of the checkout (`tests/px_repo.cmake`, framework/ template/ cli/ docs/ + pyproject, tagged `v<PX_VERSION>`), build; `new_project_list` (no preset configure: the text-scan fallback note); `new_project_hyphen` (`px init new-proj` makes `new_proj`); `new_project_seed_*` (`uv tool install` from the px repo's tag into `.build/tests/px_seed_tools`, `px init seedproj` + `px config`: framework copied, no `Fetching px`).
- `template_compat` (latest released same-major template, `px upgrade` to the checkout's, then `px new` (`--test` too: the old `tests/CMakeLists.txt` gets `px_make_tests()`)/build/run/test/list, `_format`).
- `px_cli_*`/`new_project_*`/`template_compat*` need uv (CI: pipx on Linux, brew on macOS, astral's installer on Windows).
- `header_visibility_*` (in its copy's `.build/test`: an exe not linking a lib can't include its headers, a deleted header's stub goes, an EXCLUDEd one is never made, a `CMakeLists.txt` under an EXCLUDEd dir is no nested target, `LEGACY_INCLUDES **`; `_hidden_symbol`: a SHARED lib calling an unexported symbol fails its own link; the fixture asserts lib headers are target sources, `LTO OFF`, `LTO ON` on STATIC `noheaders` (NO_INSTALL), LTO set per target (dir var OFF), `linked` includes a `PX_GENERATED_DIR` header; `_configure` expects the log line of `noheaders`, a lib without headers with `PREFIX ""`).
- `app_prebuilt_*` (`NO_PACKAGE` app: no package or headers, install; `objc_probe.mm` called on macOS only (OBJCXX enabled, `#error` without `__OBJC__`, no libobjc use; ignored elsewhere); a `GUI` exe run from its `exe/` path (`tests/run_exe.cmake`); `px_import_prebuilt` of `fixtures/prebuilt_sdk` (static `sdk`, shared versioned `dyn`), built and installed by `prebuilt_sdk_*`, plus an OPTIONAL missing one; `app` runs from build and install trees; `px_runtime_files` copy + install, also `DESTINATION extra/data`; a `NO_INSTALL` exe built but not installed, `app` installed (both need `app_prebuilt_installed`)).
- `libs_with_deps`' utfcpp has two PATCH files, the second (using `PX_DEP_SOURCE_DIR`) forcing a cache `CMAKE_CXX_FLAGS` define that `test_patch` must not see.
- `warnings_baseline` / `warnings_unknown_refused`.
- Configure-only: `api_misuse_*` (unknown keywords, two dep sources, missing dep args, a lib's own `export.hpp`, a NO_INSTALL lib an installed exe links; an installed STATIC lib with `LTO ON`, an installed lib with `vendor` in `DEPS` (`_vendor_public`), two MODULEs of one file (`_module_clash`; these, and `_generated_unwritten`, expect the call's `<file>:<line>`), a bad `LTO` value, a runtime `DESTINATION` outside `bin/`; `_import_genex_option` and `_moc_header_only` expect warnings), `dep_version_conflict`, `lock_format_newer_refused`, `lock_v0_configure`/`_stale_configure` (git protocol v0 refuses the lock's SHA: fetched via the tag's history; a commit outside it is stale; own deps dirs, not on Windows), `px_version_rejected_*` (+ `_below_oldest`), `px_version_accepted_oldest`, `px_version_undeclared_refused`, `px_version_declared_newer_refused`, `tsan_with_asan_refused`, `msan_refused_without_clang`.
- Linker and launcher (ELF): `linker_*` (a user `-fuse-ld` wins, `PX_LINKER` then ignored with a warning, `default`, an unknown one refused, `auto`: wild, mold, lld in order), `launcher_user`; `ccache_dir_own` (where ccache is found: `CCACHE_DIR` unset for it).
- `duplicate_archive` (`api_misuse CASE=duplicate_archive`, `dup/`: STATIC `state` in SHARED `a` and `b`, fmt in `a` and MODULE `c`, not counted for `b` through `a`), `_ok` (`-D DUP_OK=DUPLICATE_OK` on both: no warning), `_nested` (`CASE=duplicate_nested`: nested px project `dup_nested/` (`child::x`) and the parent's `a` both hold fmt: reported once).
- `build_type_default` (no `CMAKE_BUILD_TYPE`: RelWithDebInfo, logged `none given, profile's`; MSVC: CMake's own Debug).
- `scope_clean` (`api_misuse CASE=scope`): after `px_pre_project`/`px_post_project` the project's scope holds no `__` normal variable but `__px_compat` and `__px_state`.
- `warnings_late_plain_line` (end-of-configure warning: a `px warning:` line, no CMake Warning), `dep_messages_hidden` (`CASE=dep_messages`: `noisy_dep/`, made a git repo in the build dir, warns at configure; hidden), `compat_logged` (`api_misuse` declares 0.2 unless `-D COMPAT`: `Compat ->`). No behaviour gates while 0.x; from 1.0 each gets `compat_*` tests of both sides.

## CI
- `debug` + strict + ASan + UBSan (Ubuntu 24.04, GCC + Clang; Clang also tidy).
- Windows (cl + clang-cl, not on PRs): the driver's `if(NOT WIN32)` drops Linux-only tests, adds `libs_debug_release_deps` (CRT), `app_prebuilt_rc` (globbed `app.rc` version info).
- macOS (AppleClang, manual runs with the `macos` input only (`gh workflow run CI --ref <branch> -f macos=true`; without it a manual run checks Windows on a branch): hosted runners rarely available): the whole suite, as on Linux (no MSan, no LSan report; sanitizers abort after a report there, so expected-report tests set `abort_on_error=0`).

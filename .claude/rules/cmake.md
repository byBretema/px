---
description: CMake conventions and design decisions for px.
paths:
  - "**/CMakeLists.txt"
  - "**/*.cmake"
  - "**/CMakePresets.json"
  - "**/presets.json"
---

## Style
- `cmake_minimum_required(VERSION 3.28)`, presets version `8`. Newer features (`CMAKE_LINKER_TYPE`, `CMAKE_MSVC_RUNTIME_CHECKS`) get minimal workarounds.
- `function()` by default; `macro()` only when the caller's scope must change (`px_pre_project`, `px_post_project`, `px_setup_testing`, `px_find_dependency`, logger).
- Internal functions/macros: `__px_` prefix (`__px_make_target`): function names are global, so they must not clash with a parent project's or CMake's own `__*`. Internal vars: `__` prefix; state px's later calls read stays in the project's scope only as `__px_*` listed in `__px_state` (`base.cmake`), every other `__` variable `px_post_project()` sets is dropped at its end (`__px_drop_temporaries`; the project's `cmake/deps.cmake` ones kept; `scope_clean`), so module-level temporaries need no unset. Configure-time `find_*` with `NO_CACHE`. Locals: `snake_case`. Out vars via `PARENT_SCOPE`.
- Options and user-facing cache vars: `PX_` prefix (global cache, must not clash with a parent project's). `PX_USE_*` tooling, `PX_ENABLE_*` checks (sanitizers, hardening, coverage); others say what they do (`PX_WARNINGS_AS_ERRORS`). Framework defaults a project may override are only set `if(NOT DEFINED ...)`/`if(NOT <var>)`.
- Public surface (`docs/project.md` "Stability"): from 1.0 on, within a major only add (functions, keywords, `PX_*` options, `px` commands and flags, the root files' hooks into `cmake/px/`; an older same-major `cmake/px/` must work with a newer px, and any same-major `px` with any same-major framework: `utils/{format,crash,new_target}.cmake` args, `active_preset` lines, `<build>/exe/<name>`); never remove, rename or change what one does. Retiring one: keep it working through the major with `message(DEPRECATION "<old>: use <new>")`, remove it in the next major. While 0.x (no outside users) a behaviour change goes in directly, no gate or deprecation: CHANGELOG "Breaking". From 1.0, behaviour changes are gated on the project's `__px_compat` (`px_pre_project(PX_VERSION x.y)`): `__px_compat_before(<release that changes it> old)`, ON keeps the old behaviour, back to `PX_COMPAT_OLDEST`, whose gates go when it moves up.
- Warnings: `px_log_warning` is a CMake `WARNING` (its stack starts at the project's call), but a stackless `NOTICE` "px warning:" inside px's deferred functions (each sets `__px_deferred` first); messages of deferred functions name the user's call with its `__px_call_site` (`<file>:<line>`, `__px_call_site(<out> <regex of the call's start>...)` in logger.cmake, found by scanning `CMAKE_CURRENT_LIST_FILE`: `CMAKE_CURRENT_LIST_LINE` is px's own line; `__px_make_target` stores it as the target property `__px_call_site`); a nudge every configure repeats goes through `__px_log_warning_once(<key> <short> <text>)` (full on first configure or a changed text, INTERNAL `__px_warned_<key>` hash, else `<short>`; `header_visibility_stale_reconfigure`).
- `include_guard(DIRECTORY)` in every `framework/` module; `GNUInstallDirs` for install paths.

## Targets
- `snake_case`; tests `test_` prefix, plain names, top level only.
- Libs: real target `<PROJECT_NAME>_<name>`, `EXPORT_NAME <name>`, alias `<PROJECT_NAME>::<name>`. Exes: plain at top level, prefixed when nested.
- Sources and headers globbed over the whole target dir (extensions only in `utils/sources.cmake`: `__px_inline_exts` inl/ipp/tpp/tcc are headers verify_headers skips; `mm`/`m` sources on APPLE only, OBJCXX/OBJC enabled by `px_post_project` when `projects/`/`tests/` hold some; the CLI's `SOURCE_SUFFIXES` mirrors them), headers as target sources too (AUTOMOC, IDEs); never listed by hand, only left out with `EXCLUDE`. All `px_make_*` go through `__px_make_target`. Lib headers: included as `<ns>/<name>/<rel>` through one-line stubs in `<bin>/px_include` (`BUILD_INTERFACE`, per lib: a target sees only what it links); installed as real files to `include/<ns>/<name>/`, `include/` the interface dir. No FILE_SET: an exported target must install its interface file sets, which would ship the stubs. `verify_headers` (EXCLUDE_FROM_ALL) compiles each on its own.
- Standard: `PX_CXX_STANDARD` (project, default 23) as a `cxx_std_<n>` compile feature (`PUBLIC` on libs); `CMAKE_CXX_STANDARD` can only raise it. Dep version floors: `px_import_dependency(... COMPILERS GNU=13 ...)`, not central. Visibility hidden, PIC on, LTO on Release/RelWithDebInfo when supported, never on STATIC libs (installed LTO archives need the same compiler's LTO). Sanitizer compile flags `PRIVATE`; `-fsanitize` link flag `PUBLIC` on libs (their objects need the runtime).
- Warning flags `PRIVATE`, never leaked to consumers.
- Deps per target (`DEPS`, `PRIVATE_DEPS`), through the px wrapper `__px_dep_<ns>_<target>` (INCLUDE_DIR include, DEFINES; exportable). No catch-all dep target.
- Compiled libs: `generate_export_header` per lib (`<ns>/<name>/export.hpp` in the stub dir, `<NS>_<NAME>_API`: unique across projects, as Qt's `Q_CORE_EXPORT`; STATIC gets `<NS>_<NAME>_STATIC_DEFINE` PUBLIC, so the macro is empty).
- SHARED libs hide static deps' symbols (`__px_hide_static_deps`): `--exclude-libs,ALL` at `px_make_lib`; macOS `-load_hidden` per archive (deferred `__px_load_hidden`, walks the link closure). So an archive in two or more of a project's SHARED/MODULE libs is a copy each: warned at the outermost px project's summary, over every px project's libs (`__px_projects`, outermost first; nested ones share deps) (`__px_check_duplicate_archives`: links walked not past a shared lib nor a `__px_duplicate_ok` target, `DUPLICATE_OK` on `px_import_dependency` (the wrapper) and STATIC `px_make_lib`; labels `__px_label`/`__px_dep_name`; `duplicate_archive*`).

## Dependencies
- Only through `px_import_dependency()`; `INCLUDE_DIR` required, no auto-detection. System packages: `px_find_dependency()` (macro, so the package's variables stay; nothing fetched or patched).
- Importer owns sources: shallow `git fetch <TAG>` (or the `deps.lock` commit; refused by SHA: the TAG, then its history, `__px_fetch_ref`) into `PX_DEPS_DIR/<id>-src` (`<id>`: the URL without scheme/host and `.git`, `/` `:` `\` as `_`, lowercase), keyed by `<id>.stamp` (URL@TAG + PATCH hash, then the fetched upstream commit). Sources shared across build dirs; build trees (`<build>/_deps/`) never shared.
- `FetchContent_Declare(SOURCE_DIR ... SYSTEM EXCLUDE_FROM_ALL)` + `MakeAvailable` only for `add_subdirectory`; around it `CMAKE_MESSAGE_LOG_LEVEL` is `ERROR` unless `PX_DEPS_WARNINGS` (`NOTICE`): a dep's configure says only its errors (libs_with_deps' utfcpp patch warns, `libs_*_configure` FAIL on it). `EXCLUDE_FROM_ALL` keeps dep install rules out; `px_setup_export` adds `install(SCRIPT <dep build>/cmake_install.cmake)` only for deps installed targets need, run under the dep's build type (install(EXPORT) rules are per config).
- Dep install options defaulting OFF as a subproject go ON in `OPTIONS` (harmless: only run when needed). No usable install rules: `INSTALL_HEADERS` (automatic for header-only targets linking nothing) or keep it out of installed interfaces.
- `OPTIONS` use `CACHE FORCE`: the only way to override dep cache entries before `add_subdirectory`.
- Dep build type: plain `set(CMAKE_BUILD_TYPE)` in function scope, not `CACHE FORCE` (reconfigure loops).
- Toolchain settings (ccache, the linker, PIC, output dirs) set before deps so they reach them; ccache and the linker only where the project, toolchain or environment set none; a nested px project keeps its parent px project's.
- Mirrors: `PX_DEPS_MIRROR` (else `$PX_DEPS_MIRROR`), `<prefix>=<mirror>` pairs, first match, applied only to the fetch's remote (`__px_mirror_url` in `__px_fetch_source`, noted on the fetch line); id, stamp and lock keep the original URL (`deps_mirror`, `_malformed`).
- Patches: `cmake/patches/<ns>.patch` (git diff, preferred) or `<ns>.cmake` script (`__px_patch_script`: a function scope of its own; libs_with_deps' utfcpp scripts check it), several in order; see `cmake/patches/README.md`.
- A repo is configured by its first import (GLOBAL `__px_configured_<id>`, `_options_`, `_build_type_`); a later one (another target, a nested project's) gets that build type, its `OPTIONS` are dropped, and differing `OPTIONS`/explicit `BUILD_TYPE` warn (`__px_check_reimport`, `api_misuse_reimport`).
- A dep's configure must not change own targets: cache entries are snapshotted around `FetchContent_MakeAvailable` and restored (`__px_guard_cache`).
- No `CMAKE_DEBUG_POSTFIX`: conflicts with per-dep build types.
- No `find_package` fallback for fetched deps (dropped: bypasses patches, options, sanitizers; machine-dependent versions).

## Cross-directory state
- Normal vars are directory-scoped: use them for per-project state (`__px_base_dir`) so nested px projects keep their own.
- Global properties for cross-subdir lists: `__px_export_<project>`, `__px_fetched_<fetch_id>` (stamp), `__px_dep_of_<real target>`. Per-dep install data: `__px_dep_*` properties on the wrapper.
- Target names and functions are global: guard shared targets (`if(TARGET __px_dep_...) return()`).

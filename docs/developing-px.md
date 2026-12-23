# Developing px

## Testing

The fixtures under `tests/fixtures/` with a `projects/` dir are template
projects: `libs_with_deps`, `nested_px_tsan_lock`,
`template_example_project`, `header_visibility` and `app_prebuilt`. Each is laid over a copy of the template in
`.build/tests/<name>/` (`tests/prepare.cmake`); `px` uses this checkout's
framework there with `PX_DIR=<checkout>/framework` in the environment. Their deliberate bugs are tests in
their `tests/`, each expecting its report only with the check that finds it:
- `test_leak`: LSan (ASan or LSan, Linux);
- `test_hardened`: hardening aborts a buffer overflow in optimized builds
  without sanitizers and an out-of-bounds index in Debug (Linux; skipped
  where neither applies);
- `test_uninit`: MSan;
- `test_race` (`nested_px_tsan_lock`): TSan.

To work in one, as in any project made from the template, with this
checkout's `px` (`uv tool install -e .` once: it follows the checkout,
template included):

```sh
just prepare ALL                           # or: just prepare libs_with_deps
export PX_DIR=$PWD/framework
cd .build/tests/nested_px_tsan_lock
px test test_race --tsan
```

The test driver (`tests/CMakeLists.txt`) prepares the copies too, and builds
these setups in them, named after what they check:
- `libs_release_lto_asan`: shared, static and header-only libs with patched
  deps, Release with LTO, ASan and UBSan. Built, tested and installed, then
  used through `find_package` by a plain Release build
  (`consume_release_lto_asan`);
- `libs_multi_config`: the same libs with Ninja Multi-Config, every config
  built, tested and installed (one prefix each), then the Release one
  consumed (`consume_multi_config`);
- `libs_msan` (Clang): the libs with MSan;
- `nested_px_tsan_lock`: the libs nested in another px project, with TSan
  and a `cmake/deps.lock` that must pin a dep (a local repo, `lock_repo/`);
  its root `compile_commands.json` must list the nested project's sources
  and no dep's;
- `template_example_project`: built with a template preset, `PX_TEST_PRESET`
  (default `debug`), plus `PX_TEST_CHECKS` (default warnings as errors), and
  format checked. With clang-tidy on (`tidy=true`), its `tidy_finding` exe,
  left out of `all`, must get the template `.clang-tidy`'s finding
  (`template_example_project_tidy`). Its root `compile_commands.json` must
  list no source of fmt (`template_example_project_compile_commands`);
- `libs_coverage`: the libs with `PX_ENABLE_COVERAGE`, whose `coverage`
  target must report their sources (`test_libs` runs them). Only where the
  compiler's tool is installed (CI installs it);
- `px_cli_*`: this checkout's `px` (`cli/`, `pyproject.toml`), installed
  editable into `.build/tests/px_cli/` with uv; `px list` in the
  `libs_with_deps` copy; `px migrate-check` on `fixtures/migrate_check`
  (a moved source, a stale copy, a dropped one);
- `new_project_*`: a project made by `px init newproj` (this checkout's
  template), its refusal of a dir that isn't empty, `px set-remote`'s
  refusal inside px's own repo, `px init --name` in the current dir, plus a
  lib and an exe
  from `new_target.cmake`; its first configure fetches px at its tag from a
  local git repo of this checkout, then it builds, headers checked;
  `new_project_seed_*`: px installed by uv from that repo's tag, whose
  `px init` and `px config` copy its own `framework/` into `.deps/`
  (nothing fetched);
- `template_compat`: a project from the latest released template of this
  px's major (minor in 0.x), upgraded by `px upgrade` to this checkout, then
  driven by `px` (a lib and an exe from `px new`, build, run, strict build,
  test, list; `template_compat_format`: format check). Before the first
  such release with `cmake/px/`, the project comes from `px init` with
  `cmake/px/` marked older;
- the `px_cli_*`, `new_project_*` and `template_compat*` tests need uv (CI
  installs it); the others need neither uv nor `just`;
- `header_visibility_*`: a template project (`just prepare header_visibility`)
  where an exe that doesn't link a lib can't include its headers, a deleted
  header's stub is gone after the next configure, an `EXCLUDE`d one is never
  made (nor a `CMakeLists.txt` under it a nested target), `LEGACY_INCLUDES
  **` finds a header subdir, and a SHARED lib calling a symbol another
  doesn't export fails its own link. Its configure also checks that lib headers are target sources
  and LTO is set per target (`LTO OFF`, and `LTO ON` on a STATIC lib), and its log must name the file
  of a lib without headers and with a `PREFIX` of its own;
- `app_prebuilt_*`: an app (exes only: install rules, no package) using a
  static and a shared (versioned) prebuilt library (`px_import_prebuilt` of
  `fixtures/prebuilt_sdk`, built and installed by `prebuilt_sdk_*`) and an
  `OPTIONAL` missing one: it runs from the build tree (on Windows only if
  the DLL was copied) and from the install tree (its runtime file
  installed); its
  `GUI` exe runs from the path `px run` reads, and its `NO_INSTALL` exe is
  built but not installed;
- `warnings_baseline` / `warnings_unknown_refused`: `PX_WARNINGS` shown in
  the log, an unknown level refused.

The libs setups build in the copy's `.build/<setup>/` and install into its
`.install/<setup>/`, apart from the dirs its presets use.

Configure-only checks: `api_misuse_*` (unknown keywords, two dep sources,
missing dep arguments, a lib's own `export.hpp`, a `NO_INSTALL` lib an
installed exe links; warnings for a generator expression in `OPTIONS` and a
header-only lib with `Q_OBJECT`), `dep_version_conflict`, `lock_format_newer_refused`,
`px_version_rejected_*`, `px_version_accepted_oldest`, `px_version_undeclared_refused`,
`px_version_declared_newer_refused`, `tsan_with_asan_refused`, and
`msan_refused_without_clang` (MSan needs Clang). `compat_logged` checks the
`Compat ->` line of a project written for an older px; a behaviour gate
(from 1.0) gets `compat_*` tests configuring `api_misuse` written for the old
px and (`-D COMPAT=<x.y>`) for this one.

On Windows the driver keeps the libs setups (cl: ASan without UBSan), the
configure-only `dep_version_conflict` and `px_version_rejected_*`, and adds
`libs_debug_release_deps`: Debug with Release deps, which must link (one
CRT). CI runs it with MSVC and clang-cl on pushes to main and tags, not on
pull requests; started by hand (`gh workflow run CI --ref <branch>`) it runs
them on any branch.

macOS (AppleClang) runs the whole suite, as on Linux, in a workflow of its own
(`macos.yml`): on pushes to main and tags, or by hand (`gh workflow run macOS
--ref <branch>`). Hosted macOS runners are often unavailable, so nothing waits
for it: a run that fails, times out (5 minutes) or gets no runner leaves CI
and the release as they are.

`windows-user.yml` runs only by hand (`gh workflow run "Windows accented user"
--ref <branch>`): a build with a user folder like `C:\Users\José`, with ccache
releases that crash there and one that doesn't.

From the repo root:

```sh
just test                                  # all
just test template_example_project         # only these
just asan=true ubsan=true test             # template_example_project with other checks
```

Plain CMake: `cmake -S tests -B .build/tests [-D PX_TEST_PRESET=<preset>]
[-D "PX_TEST_CHECKS=-DPX_ENABLE_ASAN=ON;..."]`,
then `ctest --test-dir .build/tests -j 4`.

## Changing behaviour

While px is 0.x and has no outside users, a minor may break projects
outright: change the behaviour directly, without a gate or a deprecation
period, and list it in the CHANGELOG under "Breaking". The gates below are
for 1.0 on, and for the rare 0.x change worth easing.

A project keeps the behaviour of the px it declares
(`px_pre_project(PX_VERSION x.y)`, read as `__px_compat`), back to
`PX_COMPAT_OLDEST` (`framework/version.cmake`). A change to what an existing
project gets (a default, a log format, a check that now fails) is a gate:

```cmake
__px_compat_before(1.1 old)   # ON for a project written for a px before 1.1
if(old)
  # what 1.0 did
else()
  # what 1.1 does
endif()
```

The version is the release that changes it, so the version files are raised
to it while that minor is worked on (fixtures can't declare a newer px than
the framework). Each gate gets a `compat_*` test of both sides and a
CHANGELOG line naming the `PX_VERSION` that adopts it. New functions,
keywords and options need no gate: old projects don't use them.

On a new minor, `PX_COMPAT_OLDEST` becomes the minor before it (the driver
refuses an older one), and gates of releases below it go: their old side is
unreachable.

## Releasing

1. Add the version's section to `CHANGELOG.md` (`## X.Y.Z`).
2. `just publish_tag X.Y.Z` (also when the version is already X.Y.Z, as
   while a minor is worked on: it's tagged once): sets the version in `framework/version.cmake`,
   `pyproject.toml`, the template's `cmake/px/px.cmake` (`__px_version`) and its
   `px_pre_project(PX_VERSION X.Y)`, commits everything
   as `vX.Y.Z`, tags it and pushes the branch and the tag. CI runs once,
   for the tag: the branch push of a `vX.Y.Z` commit skips its jobs.
3. CI checks that the tag matches `framework/version.cmake`. Once every job
   passes (macOS isn't waited for: look at its own run), it
   publishes a GitHub Release: the version's CHANGELOG section as
   notes, and `install.sh`, `install.ps1`, pinned to the tag (what the README's one-liners download).

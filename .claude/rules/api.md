---
description: px's project-facing API (deps, targets, runtime files, install/export, coverage) and where each lives.
paths:
  - "framework/**"
  - "template/**"
  - "tests/fixtures/**"
  - "docs/**"
---

## Deps and runtime files
- Dep: one `px_import_dependency()` block in `cmake/deps.cmake`. System-only libs (Qt, Boost): plain `find_package()` there, plus `px_setup_export(PACKAGES <pkg>)` if installed targets need them. A dep's checkout: `px_dep_source_dir(<ns>::<t> <var>)`.
- Binary-only SDKs: `px_import_prebuilt(<ns>::<name> DIR ... [LIB] [DLL] [OPTIONAL])` (IMPORTED GLOBAL; SHARED ones: DLL copied next to exes and shared libs on Windows by `__px_copy_runtime_dlls` (`$<TARGET_RUNTIME_DLLS>`), runtime file installed by `__px_install_prebuilt`, `.so` symlinks too; headers and link file never installed).
- Files a build step writes: `px_runtime_files(GENERATED <path> OUTPUT_VARIABLE <var>)` (their path in the runtime dir, installed to `bin/<path>`; deferred `__px_attach_generated`: fatal if no rule writes it (multi-config: the step writes a plain `<bin dir>/px_runtime/<path>` that px copies to `bin/$<CONFIG>/`, so the check works there too; `api_misuse_generated_unwritten_multi_config`), added to the dir's target (`__px_target` dir property set by `__px_make_target`) or an ALL target; `app_prebuilt_runtime_generated_with_target`, `api_misuse_generated_unwritten`).
- Runtime dir per config on multi-config generators (`__px_runtime_dir`; MODULE subdirs rewritten to `<runtime>/$<CONFIG>/<subdir>` at the summary, `__px_module_config_dir`; `app_prebuilt_multi_config*`).
- Files loaded at run time: `px_runtime_files(<files or dirs>)` (importer.cmake; dirs as a whole, files globbed CONFIGURE_DEPENDS; copied into the runtime dir at build (deferred `__px_attach_runtime`: a custom target the dir's target depends on, else ALL), installed to `bin/`, top-level only; docs point to Qt's `qt_generate_deploy_app_script` alongside).

## Targets
- New one: `px new <name> [--lib|--static|--header|--module|--test]` (`utils/new_target.cmake`; `--test`: `tests/test_<name>/`, prefix added, `new_project_test`).
- `MODULE` libs (plugins, `__px_module`): file `<name>` (no prefix; same file twice fatal, `__px_check_module_file`), LIBRARY_OUTPUT_DIRECTORY = runtime dir, installed to `bin/<its subdir of the runtime dir>` with a matching RPATH (`__px_install_module`); macOS: also copied into each GUI exe's bundle `Contents/PlugIns/<subdir>` (build: deferred `__px_bundle_modules`; install: same, one INSTALL_RPATH list for every copy; bundle exes' RPATH from `Contents/MacOS`, `__px_bundle_rpath`; `app_prebuilt_module_bundle*`, APPLE only), never exported, own `export.hpp`, DEPS only, no `--no-undefined`.
- `PCH <headers>` only with `PX_USE_PCH` (off; `--pch`), never under tidy; ccache gets `sloppiness=pch_*` (cache.cmake), Clang `-fno-pch-timestamp`.
- `EXCLUDE <globs>` (relative to the target dir; a dir drops its tree) leaves sources and headers out.
- `LTO ON|OFF` per target (`__px_set_lto` sets it ON/OFF on every own target; STATIC off by default, `LTO ON` allowed only if not installed (`px_setup_export` fatal: `api_misuse_lto_installed`); `configs/global.cmake` sets the dir var `CMAKE_INTERPROCEDURAL_OPTIMIZATION` OFF, defined, for deps (SVT-AV1 enables its own LTO when undefined) and others' targets (Qt `BIG_RESOURCES`); a project setting it ON or the `_<CONFIG>` ones is warned).
- `NO_INSTALL` (exes, libs) keeps it out of `px_setup_export` (fatal if an installed target needs it); a lib only NO_INSTALL targets link (tests aren't registered, so don't count) is dropped too, unless `INSTALL` (libs; `__px_drop_no_install`: roots = exes, MODULEs, INSTALL libs, libs nobody links; kept = their link closure; `app_prebuilt`'s `helper`, `api_misuse_install_kept`).
- `GUI` (exes: `WIN32_EXECUTABLE` + `/ENTRY:mainCRTStartup` on MSVC, `MACOSX_BUNDLE`; `<build>/exe/<name>` is the bundle's binary).
- `LEGACY_INCLUDES [<subdirs>|**]` (libs; warns; `**`: every dir holding a header) adds `"<lib>/<path>"` stubs (`<bin>/px_include_legacy`) and the lib dir + subdirs, BUILD_INTERFACE.
- Generated headers: `${PX_GENERATED_DIR}` (`<project bin>/px_generated`, on every own target's include path).
- Targets link only what they list: `px_make_*(<name> ... DEPS <targets>)`, compiled libs also `PRIVATE_DEPS`. Link libs as `<PROJECT_NAME>::<name>` (`myproj::core`), never by plain name; exes have the alias too (custom commands, genexes; libs_with_deps' `lib_tool_ran`). `px_make_*` set `PX_TARGET` (real name, caller's scope) for `target_*` calls.
- Lib headers are included as `"<project>/<name>/<rel>"` (stubs in `<bin>/px_include` forward to `projects/<name>/<rel>`). Compiled libs export only symbols marked `<PROJECT>_<NAME>_API` (generated `<project>/<name>/export.hpp`; empty for STATIC).

## Install, package, coverage
- `px_setup_export(NO_PACKAGE)`: runtime only (no export set, headers, STATIC/HEADER_ONLY libs (`__px_drop_link_only`), interface deps; SHARED deps still via their install rules); `app_prebuilt` uses it (SHARED `engine`, HEADER_ONLY `consts`, `absent.cmake`).
- Install bundles only the deps installed targets need (interface deps; SHARED deps for runtime), via the dep's own install rules (from its build dir: patches kept) or, for `INSTALL_HEADERS`/target-less deps and header-only targets linking nothing (their compile requirements copied as `INSTALL_INTERFACE`), px-installed headers. `pxConfig.cmake` finds them with the built version as floor. A SHARED lib's `PRIVATE_DEPS` stay out. A dep without usable install rules fails at generate ("not in any export set"): see `px_import_dependency` docs.
- `px install` (`--target install`): into the preset's `installDir`, `.install/<preset>/`; plain `cmake` without presets keeps CMake's default prefix.
- `px package` (`--target package`/`package_source`): CPack TGZ (ZIP on Windows) of the install tree into `<build>/packages/`; `cpack -G <gen>` for others. Installed exes find px shared libs via relative RPATH (`$ORIGIN/../lib`).
- Coverage (`configs/coverage.cmake`, report `utils/coverage_report.cmake`): llvm-cov (Clang, AppleClang via `xcrun`, clang-cl), gcovr + gcov (GCC), OpenCppCoverage (MSVC); reports `px_make_exe`/`px_make_lib` dirs. `px coverage` configures `.build/coverage` with `-D PX_ACTIVE_PRESET=` (keeps `active_preset`). clang-cl link runtimes: `__px_clang_cl_runtime` (`configs/sanitizers.cmake`).
